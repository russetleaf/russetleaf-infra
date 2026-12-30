# The alerting module, checked on a plan with a mocked AWS provider, so the test needs
# no credentials (Phase 3 steps 1.7 and 1.9). The IDs and ARNs are made up.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  # A mocked policy document's JSON would be a random string, which the topic policy
  # refuses; any valid document serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

# Each topic gets its own valid ARN, which the topic policy needs and the channel
# configurations are checked against
override_resource {
  target = aws_sns_topic.this["alerts"]
  values = {
    arn = "arn:aws:sns:us-east-1:111111111111:rl-aws-alerts"
  }
}

override_resource {
  target = aws_sns_topic.this["critical"]
  values = {
    arn = "arn:aws:sns:us-east-1:111111111111:rl-aws-critical"
  }
}

variables {
  scope         = "aws"
  kms_key_arn   = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  slack_team_id = "T0000000000"
  slack_channel_ids = {
    alerts   = "C0000000001"
    critical = "C0000000002"
  }
}

run "topics_and_channels_only" {
  command = plan

  assert {
    condition     = toset(keys(aws_sns_topic.this)) == toset(["alerts", "critical"]) && aws_sns_topic.this["alerts"].name == "rl-aws-alerts"
    error_message = "By default (step 1.7 decision 2's recommendation A, pending), the module must create only the alerts and critical topics, named rl-<scope>-<key>."
  }

  assert {
    condition     = toset(keys(aws_chatbot_slack_channel_configuration.this)) == toset(["alerts", "critical"])
    error_message = "By default, the module must create no #rl-costs channel configuration."
  }

  assert {
    condition     = alltrue([for t in aws_sns_topic.this : t.kms_master_key_id == var.kms_key_arn])
    error_message = "Every topic must be encrypted with the given KMS key."
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.this) == 0 && length(aws_cloudwatch_metric_alarm.alb_5xx_rate) == 0
    error_message = "Without ARNs, the module must create no alarms."
  }

  assert {
    condition     = alltrue([for c in aws_chatbot_slack_channel_configuration.this : c.region == "us-west-2" && c.slack_team_id == "T0000000000" && toset(c.guardrail_policy_arns) == toset(["arn:aws:iam::aws:policy/AWSDenyAll"])])
    error_message = "Every channel configuration must be in us-west-2, in the given workspace, with the AWSDenyAll guardrail."
  }

  assert {
    condition     = aws_chatbot_slack_channel_configuration.this["alerts"].slack_channel_id == "C0000000001" && length(aws_chatbot_slack_channel_configuration.this["alerts"].sns_topic_arns) == 2 && length(aws_chatbot_slack_channel_configuration.this["critical"].sns_topic_arns) == 1
    error_message = "The alerts channel must read the alerts and critical topics, the critical channel only its own."
  }
}

run "alarms_from_arns" {
  command = plan

  variables {
    alb_arn                   = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/k8s-wordpress-abc/0123456789abcdef"
    rds_instance_arns         = { primary = "arn:aws:rds:us-east-1:111111111111:db:rl-use1-wordpress" }
    rds_replica_arns          = { replica = "arn:aws:rds:us-east-1:111111111111:db:rl-use1-wordpress-replica" }
    elasticache_cluster_arns  = { "001" = "arn:aws:elasticache:us-east-1:111111111111:cluster:rl-use1-cache-001" }
    rds_allocated_storage_gib = 50
    rds_max_connections       = 200
  }

  assert {
    condition = toset(keys(aws_cloudwatch_metric_alarm.this)) == toset([
      "alb-response-time",
      "rds-primary-cpu", "rds-primary-free-storage", "rds-primary-connections",
      "rds-replica-replica-lag",
      "cache-001-memory", "cache-001-evictions",
    ]) && length(aws_cloudwatch_metric_alarm.alb_5xx_rate) == 1
    error_message = "Each input ARN must get its alarms: ALB response time and 5xx rate; RDS CPU, free storage, connections and replica lag; ElastiCache memory and evictions."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["alb-response-time"].dimensions["LoadBalancer"] == "app/k8s-wordpress-abc/0123456789abcdef" && aws_cloudwatch_metric_alarm.this["rds-primary-cpu"].dimensions["DBInstanceIdentifier"] == "rl-use1-wordpress" && aws_cloudwatch_metric_alarm.this["cache-001-memory"].dimensions["CacheClusterId"] == "rl-use1-cache-001"
    error_message = "The dimensions must be taken from the ARNs."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["rds-primary-free-storage"].threshold == 5368709120 && aws_cloudwatch_metric_alarm.this["rds-primary-connections"].threshold == 180
    error_message = "Free storage must alarm below 10% of the allocated storage, connections above 90% of max_connections."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.this["rds-replica-replica-lag"].evaluation_periods == 10 && aws_cloudwatch_metric_alarm.this["rds-primary-cpu"].evaluation_periods == 5 && aws_cloudwatch_metric_alarm.this["rds-primary-cpu"].period == 60
    error_message = "The alarms must use AWS's recommended period and datapoints."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.alb_5xx_rate[0].alarm_name == "rl-aws-alb-5xx-rate" && length(aws_cloudwatch_metric_alarm.alb_5xx_rate[0].metric_query) == 4
    error_message = "The 5xx-rate alarm must compute the rate from the target, ALB and request counts."
  }
}

# Step 1.7 decision 2's option B (pending the operator): the costs topic, its
# publishers and the #rl-costs channel
run "costs_alerts_option_b" {
  command = plan

  variables {
    costs_alerts = true
    slack_channel_ids = {
      alerts   = "C0000000001"
      critical = "C0000000002"
      costs    = "C0000000003"
    }
  }

  override_resource {
    target = aws_sns_topic.this["costs"]
    values = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-aws-costs"
    }
  }

  assert {
    condition     = toset(keys(aws_sns_topic.this)) == toset(["alerts", "critical", "costs"]) && aws_chatbot_slack_channel_configuration.this["costs"].slack_channel_id == "C0000000003"
    error_message = "With costs_alerts, the module must also create the costs topic and the #rl-costs channel configuration."
  }
}

# A costs channel without costs_alerts is refused, so option B is never half built
run "refuses_costs_channel_without_option_b" {
  command = plan

  variables {
    slack_channel_ids = {
      alerts   = "C0000000001"
      critical = "C0000000002"
      costs    = "C0000000003"
    }
  }

  expect_failures = [
    var.slack_channel_ids,
  ]
}

# A deliberately broken input must fail (Phase 3 step 1.9's test)
run "refuses_bad_inputs" {
  command = plan

  variables {
    slack_channel_ids = {
      alerts   = "#rl-aws-alerts"
      critical = "C0000000002"
    }
    alb_arn = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/net/nlb/0123456789abcdef"
  }

  expect_failures = [
    var.slack_channel_ids,
    var.alb_arn,
  ]
}
