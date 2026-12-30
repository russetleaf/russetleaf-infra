# aws.russetleaf.dev's AWS alerting (Phase 3 step 1.7): SNS topics, CloudWatch alarms
# for the ALB, RDS and ElastiCache, and the Amazon Q Developer in chat applications
# channel configurations that post the topics to Slack. Created and destroyed with the
# demo stack. The alarm settings follow AWS's "Recommended alarms" (CloudWatch User
# Guide) where it gives them: a 60-second period and five datapoints out of five, ten
# for replica lag; the thresholds are inputs.

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # Which topics post to which channel: #rl-aws-alerts gets every warning and critical
  # alert of the site, #rl-critical the critical ones (Phase 3 design, "Slack
  # channels"). The costs topic and #rl-costs exist only with costs_alerts, step 1.7
  # decision 2's option B, which is pending the operator; the default, false, is the
  # spec's recommendation A (the costs alerts stay on rl-org-costs in the management
  # account)
  channel_topics = merge(
    {
      alerts   = ["alerts", "critical"]
      critical = ["critical"]
    },
    var.costs_alerts ? { costs = ["costs"] } : {},
  )

  topic_publishers = merge(
    {
      alerts   = ["cloudwatch.amazonaws.com"]
      critical = ["cloudwatch.amazonaws.com"]
    },
    var.costs_alerts ? { costs = var.cost_publishers } : {},
  )

  # The dimensions CloudWatch uses, taken from the ARNs: an ALB's LoadBalancer is the
  # part after "loadbalancer/" (app/<name>/<id>), an RDS instance's identifier and an
  # ElastiCache node's ID the last field
  alb_dimension = var.alb_arn == null ? null : regex("loadbalancer/(app/[^/]+/[0-9a-f]+)$", var.alb_arn)[0]
  rds_ids       = { for key, arn in var.rds_instance_arns : key => element(split(":", arn), 6) }
  replica_ids   = { for key, arn in var.rds_replica_arns : key => element(split(":", arn), 6) }
  cache_ids     = { for key, arn in var.elasticache_cluster_arns : key => element(split(":", arn), 6) }

  metric_alarms = merge(
    local.alb_dimension == null ? {} : {
      "alb-response-time" = {
        description        = "ALB: the targets' 95th percentile response time is above ${var.alb_target_response_time_seconds} s"
        severity           = "alerts"
        namespace          = "AWS/ApplicationELB"
        metric_name        = "TargetResponseTime"
        dimensions         = { LoadBalancer = local.alb_dimension }
        statistic          = null
        extended_statistic = "p95"
        operator           = "GreaterThanThreshold"
        threshold          = var.alb_target_response_time_seconds
        datapoints         = 5
        treat_missing_data = "notBreaching"
      }
    },
    merge([for key, id in local.rds_ids : {
      "rds-${key}-cpu" = {
        description        = "RDS ${id}: average CPU above ${var.rds_cpu_percent}%"
        severity           = "alerts"
        namespace          = "AWS/RDS"
        metric_name        = "CPUUtilization"
        dimensions         = { DBInstanceIdentifier = id }
        statistic          = "Average"
        extended_statistic = null
        operator           = "GreaterThanThreshold"
        threshold          = var.rds_cpu_percent
        datapoints         = 5
        treat_missing_data = "missing"
      }
      "rds-${key}-free-storage" = {
        description        = "RDS ${id}: free storage below 10% of ${var.rds_allocated_storage_gib} GiB"
        severity           = "critical"
        namespace          = "AWS/RDS"
        metric_name        = "FreeStorageSpace"
        dimensions         = { DBInstanceIdentifier = id }
        statistic          = "Minimum"
        extended_statistic = null
        operator           = "LessThanThreshold"
        threshold          = floor(var.rds_allocated_storage_gib * 0.1 * 1073741824)
        datapoints         = 5
        treat_missing_data = "missing"
      }
      "rds-${key}-connections" = {
        description        = "RDS ${id}: connections above 90% of max_connections (${var.rds_max_connections})"
        severity           = "alerts"
        namespace          = "AWS/RDS"
        metric_name        = "DatabaseConnections"
        dimensions         = { DBInstanceIdentifier = id }
        statistic          = "Average"
        extended_statistic = null
        operator           = "GreaterThanThreshold"
        threshold          = floor(var.rds_max_connections * 0.9)
        datapoints         = 5
        treat_missing_data = "missing"
      }
    }]...),
    { for key, id in local.replica_ids : "rds-${key}-replica-lag" => {
      description        = "RDS ${id}: replica lag above ${var.rds_replica_lag_seconds} s"
      severity           = "alerts"
      namespace          = "AWS/RDS"
      metric_name        = "ReplicaLag"
      dimensions         = { DBInstanceIdentifier = id }
      statistic          = "Maximum"
      extended_statistic = null
      operator           = "GreaterThanThreshold"
      threshold          = var.rds_replica_lag_seconds
      datapoints         = 10
      treat_missing_data = "missing"
    } },
    merge([for key, id in local.cache_ids : {
      "cache-${key}-memory" = {
        description        = "ElastiCache ${id}: memory use above ${var.elasticache_memory_percent}%"
        severity           = "alerts"
        namespace          = "AWS/ElastiCache"
        metric_name        = "DatabaseMemoryUsagePercentage"
        dimensions         = { CacheClusterId = id }
        statistic          = "Average"
        extended_statistic = null
        operator           = "GreaterThanThreshold"
        threshold          = var.elasticache_memory_percent
        datapoints         = 5
        treat_missing_data = "missing"
      }
      "cache-${key}-evictions" = {
        description        = "ElastiCache ${id}: more than ${var.elasticache_evictions} evictions a minute"
        severity           = "alerts"
        namespace          = "AWS/ElastiCache"
        metric_name        = "Evictions"
        dimensions         = { CacheClusterId = id }
        statistic          = "Sum"
        extended_statistic = null
        operator           = "GreaterThanThreshold"
        threshold          = var.elasticache_evictions
        datapoints         = 5
        treat_missing_data = "notBreaching"
      }
    }]...),
  )
}

# --- Topics ---

resource "aws_sns_topic" "this" {
  for_each = local.topic_publishers

  name              = "rl-${var.scope}-${each.key}"
  kms_master_key_id = var.kms_key_arn
}

data "aws_iam_policy_document" "topic" {
  for_each = local.topic_publishers

  statement {
    sid       = "ServicesPublish"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.this[each.key].arn]
    principals {
      type        = "Service"
      identifiers = each.value
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "this" {
  for_each = local.topic_publishers

  arn    = aws_sns_topic.this[each.key].arn
  policy = data.aws_iam_policy_document.topic[each.key].json
}

# The statements the topics' KMS key policy needs: the publishers only, from this
# account. PENDING THE OPERATOR (step 1.7 spec, decisions 5 and 6): the key as an
# input rather than created here, and no Amazon Q Developer grant on it. Amazon Q
# Developer gets no grant, unlike Security Tooling's alert key:
# SNS decrypts before it delivers to the subscription, and AWS's troubleshooting
# page asks only that "you must give permissions to the sending services in your
# AWS KMS key policy to post events to the encrypted SNS topics". Step 1.7's test
# (aws cloudwatch set-alarm-state posting to #rl-aws-alerts) confirms delivery.
data "aws_iam_policy_document" "kms" {
  # checkov:skip=CKV_AWS_109:Statements for a key policy, where Resource "*" means this key only; access is limited by the principals to kms:Decrypt and kms:GenerateDataKey*
  # checkov:skip=CKV_AWS_111:Statements for a key policy, where Resource "*" means this key only; access is limited by the principals to kms:Decrypt and kms:GenerateDataKey*
  # checkov:skip=CKV_AWS_356:Statements for a key policy, where Resource "*" means this key only; access is limited by the principals to kms:Decrypt and kms:GenerateDataKey*
  statement {
    sid       = "AlertTopicPublishers"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = distinct(flatten(values(local.topic_publishers)))
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

# --- Alarms ---

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.metric_alarms

  alarm_name          = "rl-${var.scope}-${each.key}"
  alarm_description   = each.value.description
  namespace           = each.value.namespace
  metric_name         = each.value.metric_name
  dimensions          = each.value.dimensions
  statistic           = each.value.statistic
  extended_statistic  = each.value.extended_statistic
  comparison_operator = each.value.operator
  threshold           = each.value.threshold
  period              = 60
  evaluation_periods  = each.value.datapoints
  datapoints_to_alarm = each.value.datapoints
  treat_missing_data  = each.value.treat_missing_data
  alarm_actions       = [aws_sns_topic.this[each.value.severity].arn]
  ok_actions          = [aws_sns_topic.this[each.value.severity].arn]
}

# The 5xx rate: the targets' and the ALB's own 5xx answers as a share of all requests,
# with a missing count read as zero
resource "aws_cloudwatch_metric_alarm" "alb_5xx_rate" {
  count = local.alb_dimension == null ? 0 : 1

  alarm_name          = "rl-${var.scope}-alb-5xx-rate"
  alarm_description   = "ALB: more than ${var.alb_5xx_rate_percent}% of requests answered with a 5xx code"
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.alb_5xx_rate_percent
  evaluation_periods  = 5
  datapoints_to_alarm = 5
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.this["critical"].arn]
  ok_actions          = [aws_sns_topic.this["critical"].arn]

  metric_query {
    id          = "rate"
    expression  = "100 * (FILL(target5xx, 0) + FILL(elb5xx, 0)) / requests"
    label       = "5xx rate (%)"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = {
      target5xx = "HTTPCode_Target_5XX_Count"
      elb5xx    = "HTTPCode_ELB_5XX_Count"
      requests  = "RequestCount"
    }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = metric_query.value
        dimensions  = { LoadBalancer = local.alb_dimension }
        period      = 60
        stat        = "Sum"
      }
    }
  }
}

# --- Amazon Q Developer in chat applications ---

# The channels' role: AWS's "Notification permissions" template
# (AWS-Chatbot-NotificationsOnly-Policy: cloudwatch Describe, Get and List), with the
# AWSDenyAll guardrail, so the channels only receive alerts, as in Security Tooling
# (Phase 1 step 2.1b spec, decision 5)
data "aws_iam_policy_document" "chat_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["chatbot.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "chat_notifications" {
  # checkov:skip=CKV_AWS_356:AWS's Notification permissions template, read-only CloudWatch on "*"
  statement {
    actions   = ["cloudwatch:Describe*", "cloudwatch:Get*", "cloudwatch:List*"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "chat" {
  name               = "rl-${var.scope}-chat-notifications"
  description        = "Amazon Q Developer channel role for the ${var.scope} alert channels; notifications only"
  assume_role_policy = data.aws_iam_policy_document.chat_trust.json
}

resource "aws_iam_role_policy" "chat" {
  name   = "notifications-only"
  role   = aws_iam_role.chat.id
  policy = data.aws_iam_policy_document.chat_notifications.json
}

# The service's API has no us-east-1 endpoint, so the configurations are in us-west-2,
# which the Region SCP allows for it (a global service); the topics stay in the
# provider's Region (Security Tooling's slack.tf)
resource "aws_chatbot_slack_channel_configuration" "this" {
  # checkov:skip=CKV_RL_3:Amazon Q Developer in chat applications has no us-east-1 endpoint; global service, allowed by the Region SCP
  for_each = local.channel_topics

  region             = "us-west-2"
  configuration_name = "rl-${var.scope}-${each.key}"
  iam_role_arn       = aws_iam_role.chat.arn
  slack_team_id      = var.slack_team_id
  slack_channel_id   = var.slack_channel_ids[each.key]
  sns_topic_arns     = [for topic in each.value : aws_sns_topic.this[topic].arn]
  logging_level      = "ERROR"

  # The default guardrail is AdministratorAccess; AWSDenyAll keeps anything from being
  # run in AWS from Slack
  guardrail_policy_arns = ["arn:aws:iam::aws:policy/AWSDenyAll"]
}
