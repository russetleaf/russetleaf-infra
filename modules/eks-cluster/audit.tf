# The audit-log pipeline (ADR 1033, step 1.4 spec, "Audit logs"): the control plane's
# audit log goes to CloudWatch Logs (1 day, main.tf), and a subscription filter sends
# every event to the Firehose stream rl-<site>-eks-audit, which delivers it to the Log
# Archive account's Kubernetes audit bucket (envs/security's k8s-audit.tf: Object
# Lock, 1 year, SSE-S3) under the site's own prefix, rl-<site>/. The bucket policy
# that admits this stream's role is envs/security's, applied locally.
#
# Three CloudWatch Logs metric filters watch the audit log for the persistence alerts
# of ADR 1034, with the same logic as the on-premises Loki rules
# (russetleaf-gitops platform/logging/base/rules/kube-audit.yaml), and each feeds a
# CloudWatch alarm of the same name that notifies the alerting module's SNS topics
# (step 1.7), passed in var.alarm_topic_arns.

locals {
  audit_stream_name = "${local.site_prefix}-eks-audit"
  audit_prefix      = "${local.site_prefix}/"

  # Identities expected to create workloads or change webhooks on EKS: Argo CD's
  # application controller, the system's own identities, EKS's own (eks:*, such as
  # the add-on manager) and the controllers that manage their own objects, as on
  # premises; plus var.audit_expected_users (the CI apply role's session, which
  # installs Cilium and Karpenter through the Helm provider)
  workload_expected_users = concat([
    "system:serviceaccount:argocd:argocd-application-controller",
    "system:serviceaccount:kube-system:*",
    "system:node:*",
    "system:kube-controller-manager",
    "eks:*",
  ], var.audit_expected_users)

  webhook_expected_users = concat([
    "system:serviceaccount:argocd:argocd-application-controller",
    "system:serviceaccount:cert-manager:cert-manager-cainjector",
    "system:serviceaccount:external-secrets:external-secrets-cert-controller",
    "system:serviceaccount:monitoring:monitoring-kube-prometheus-admission",
    "eks:*",
  ], var.audit_expected_users)

  workload_resources = ["pods", "deployments", "daemonsets", "statefulsets", "replicasets", "jobs", "cronjobs"]
  webhook_resources  = ["validatingwebhookconfigurations", "mutatingwebhookconfigurations"]
  change_verbs       = ["create", "update", "patch", "delete", "deletecollection"]

  audit_filters = {
    KubeWorkloadCreatedOutsideArgoCD = join(" && ", concat(
      [
        "($.verb = \"create\")",
        "($.stage != \"RequestReceived\")",
        "($.objectRef.subresource NOT EXISTS)",
        "(${join(" || ", [for r in local.workload_resources : "$.objectRef.resource = \"${r}\""])})",
      ],
      [for u in local.workload_expected_users : "($.user.username != \"${u}\")"],
    ))

    KubeAdmissionWebhookChanged = join(" && ", concat(
      [
        "($.stage != \"RequestReceived\")",
        "(${join(" || ", [for r in local.webhook_resources : "$.objectRef.resource = \"${r}\""])})",
        "(${join(" || ", [for v in local.change_verbs : "$.verb = \"${v}\""])})",
      ],
      [for u in local.webhook_expected_users : "($.user.username != \"${u}\")"],
    ))

    # Secrets are logged at the Metadata level, without their type, so this watches
    # the controller manager filling in a token: it updates a Secret only when one of
    # type kubernetes.io/service-account-token was created (as on premises)
    KubeTokenSecretCreated = join(" && ", [
      "($.stage != \"RequestReceived\")",
      "($.objectRef.resource = \"secrets\")",
      "($.verb = \"update\")",
      "($.user.username = \"system:kube-controller-manager\")",
    ])
  }
}

# Firehose's role: write to the Log Archive bucket under the site's prefix only
data "aws_iam_policy_document" "firehose_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "firehose" {
  name               = "${local.audit_stream_name}-firehose"
  description        = "Firehose ${local.audit_stream_name} writes the EKS audit log to Log Archive (Phase 3 step 1.4)"
  assume_role_policy = data.aws_iam_policy_document.firehose_trust.json
  tags               = var.tags
}

data "aws_iam_policy_document" "firehose" {
  statement {
    # PENDING the operator: the step 1.4 spec's decision on the Firehose role's S3
    # actions (russetleaf-docs pull request #807); these actions may change with it
    sid       = "BucketLocation"
    actions   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketMultipartUploads"]
    resources = [var.log_archive_bucket_arn]
  }

  statement {
    # PENDING the operator: the step 1.4 spec's decision on the Firehose role's S3
    # actions (russetleaf-docs pull request #807); these actions may change with it
    sid       = "WriteUnderSitePrefix"
    actions   = ["s3:AbortMultipartUpload", "s3:PutObject"]
    resources = ["${var.log_archive_bucket_arn}/${local.audit_prefix}*"]
  }
}

resource "aws_iam_role_policy" "firehose" {
  name   = "write-log-archive"
  role   = aws_iam_role.firehose.id
  policy = data.aws_iam_policy_document.firehose.json
}

resource "aws_kinesis_firehose_delivery_stream" "audit" {
  # checkov:skip=CKV_AWS_241:Accepted deviation, step 1.4 spec decision 8 (decided 2026-12-29: A). Requirement: the stream holds records at most minutes (5 MiB or 300 s buffer) before delivery, and the record is the year-long copy in Log Archive under that bucket's SSE-S3 encryption (AES256) and Object Lock; used only for this transit copy. Limits: Firehose encrypts interim storage at rest with an AWS-owned KMS key and delivers over TLS, its role may write only under its own prefix of the Log Archive bucket, and the stream is destroyed with the stack
  # Decision 8 of the step 1.4 spec (customer-managed keys for the audit log's Firehose
  # stream and log group; cryptography), decided 2026-12-29: A. The AWS-owned key is
  # var.audit_log_encryption's only accepted value, aws-managed
  name        = local.audit_stream_name
  destination = "extended_s3"

  server_side_encryption {
    enabled  = true
    key_type = "AWS_OWNED_CMK"
  }

  extended_s3_configuration {
    role_arn            = aws_iam_role.firehose.arn
    bucket_arn          = var.log_archive_bucket_arn
    prefix              = "${local.audit_prefix}audit/!{timestamp:yyyy/MM/dd}/"
    error_output_prefix = "${local.audit_prefix}errors/!{firehose:error-output-type}/!{timestamp:yyyy/MM/dd}/"
    buffering_size      = 5
    buffering_interval  = 300
    # CloudWatch Logs sends subscription data already gzip-compressed
    compression_format = "UNCOMPRESSED"
  }

  tags = var.tags

  depends_on = [aws_iam_role_policy.firehose]
}

# CloudWatch Logs' role: put records into this stream only, for this log group only
data "aws_iam_policy_document" "logs_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:logs:${local.region}:${local.account_id}:log-group:${local.cluster_log_group}:*"]
    }
  }
}

resource "aws_iam_role" "logs" {
  name               = "${local.audit_stream_name}-logs"
  description        = "CloudWatch Logs sends the EKS audit log to Firehose ${local.audit_stream_name} (Phase 3 step 1.4)"
  assume_role_policy = data.aws_iam_policy_document.logs_trust.json
  tags               = var.tags
}

data "aws_iam_policy_document" "logs" {
  statement {
    actions   = ["firehose:PutRecord", "firehose:PutRecordBatch"]
    resources = [aws_kinesis_firehose_delivery_stream.audit.arn]
  }
}

resource "aws_iam_role_policy" "logs" {
  name   = "put-firehose"
  role   = aws_iam_role.logs.id
  policy = data.aws_iam_policy_document.logs.json
}

resource "aws_cloudwatch_log_subscription_filter" "audit" {
  name            = local.audit_stream_name
  log_group_name  = aws_cloudwatch_log_group.cluster.name
  filter_pattern  = ""
  destination_arn = aws_kinesis_firehose_delivery_stream.audit.arn
  role_arn        = aws_iam_role.logs.arn

  depends_on = [aws_iam_role_policy.logs]
}

resource "aws_cloudwatch_log_metric_filter" "audit" {
  for_each = local.audit_filters

  name           = each.key
  log_group_name = aws_cloudwatch_log_group.cluster.name
  pattern        = "{ ${each.value} }"

  metric_transformation {
    name      = each.key
    namespace = var.audit_metric_namespace
    value     = "1"
  }

  lifecycle {
    precondition {
      condition     = length("{ ${each.value} }") <= 1024
      error_message = "A CloudWatch Logs filter pattern is at most 1024 characters; shorten var.audit_expected_users."
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "audit" {
  for_each = local.audit_filters

  alarm_name          = each.key
  alarm_description   = "${each.key} on ${local.name} (ADR 1034): a match in the EKS audit log; see the runbook of the same name."
  namespace           = var.audit_metric_namespace
  metric_name         = each.key
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
  tags                = var.tags

  depends_on = [aws_cloudwatch_log_metric_filter.audit]
}
