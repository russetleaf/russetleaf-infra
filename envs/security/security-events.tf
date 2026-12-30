# Security events forwarded to the security tenant of Loki on rl-onprem (Phase 1 step
# 7.15 spec, decision 1: A, the operator's answer of 2026-12-29): GuardDuty findings
# and the CloudTrail management events of interest, among them the fourteen of the CIS
# AWS Foundations Benchmark's monitoring items (Security Hub CSPM's CloudWatch.1-14;
# project review finding 1e), from every account and Region to an event bus in
# Security Tooling, then through a Firehose stream with an HTTP endpoint destination,
# https://aws-events.russetleaf.dev, to Alloy's loki.source.awsfirehose in the
# namespace logging-aws (russetleaf-gitops platform/logging-aws). No AWS key is held
# in the cluster; Firehose authenticates with its access key, which Alloy checks, and
# with a Cloudflare Access service token in the same header if Access accepts it from
# X-Amz-Firehose-Access-Key (the spec's "For the build"; the hand-off sets the value).
# The Log Archive copies stay the authoritative record (ADR 1058).
#
# The names of the event bus and the stream, rl-org-security-events, follow the
# naming standard's rl-<scope>-<purpose>, proposed for these two kinds and pending the
# operator (the step 7.15 spec, "Pending decisions").

locals {
  security_events_bus_name = "rl-org-security-events"
  security_events_bus_arn  = "arn:aws:events:us-east-1:${var.account_ids["security"]}:event-bus/${local.security_events_bus_name}"
  security_events_url      = "https://aws-events.russetleaf.dev/awsfirehose/api/v1/push"

  # A CloudTrail management event, matched on the record's own fields, not on
  # detail-type, as the sign-in alert is (alerts.tf)
  cloudtrail_events = {
    # CloudWatch.4: IAM policy changes
    iam = { "iam.amazonaws.com" = [
      "DeleteGroupPolicy", "DeleteRolePolicy", "DeleteUserPolicy", "PutGroupPolicy",
      "PutRolePolicy", "PutUserPolicy", "CreatePolicy", "DeletePolicy",
      "CreatePolicyVersion", "DeletePolicyVersion", "AttachRolePolicy",
      "DetachRolePolicy", "AttachUserPolicy", "DetachUserPolicy", "AttachGroupPolicy",
      "DetachGroupPolicy",
    ] }
    # CloudWatch.5: CloudTrail configuration changes (StopLogging among them);
    # CloudWatch.9: AWS Config configuration changes
    logging = {
      "cloudtrail.amazonaws.com" = ["CreateTrail", "UpdateTrail", "DeleteTrail", "StartLogging", "StopLogging"]
      "config.amazonaws.com"     = ["StopConfigurationRecorder", "DeleteDeliveryChannel", "PutDeliveryChannel", "PutConfigurationRecorder"]
    }
    # CloudWatch.7: customer managed keys disabled or scheduled for deletion;
    # CloudWatch.8: S3 bucket policy changes
    data = {
      "kms.amazonaws.com" = ["DisableKey", "ScheduleKeyDeletion"]
      "s3.amazonaws.com" = [
        "PutBucketAcl", "PutBucketPolicy", "PutBucketCors", "PutBucketLifecycle",
        "PutBucketReplication", "DeleteBucketPolicy", "DeleteBucketCors",
        "DeleteBucketLifecycle", "DeleteBucketReplication",
      ]
    }
    # CloudWatch.10: security groups; CloudWatch.11: network ACLs; CloudWatch.12:
    # network gateways
    network = { "ec2.amazonaws.com" = [
      "AuthorizeSecurityGroupIngress", "AuthorizeSecurityGroupEgress",
      "RevokeSecurityGroupIngress", "RevokeSecurityGroupEgress", "CreateSecurityGroup",
      "DeleteSecurityGroup", "CreateNetworkAcl", "CreateNetworkAclEntry",
      "DeleteNetworkAcl", "DeleteNetworkAclEntry", "ReplaceNetworkAclEntry",
      "ReplaceNetworkAclAssociation", "CreateCustomerGateway", "DeleteCustomerGateway",
      "AttachInternetGateway", "CreateInternetGateway", "DeleteInternetGateway",
      "DetachInternetGateway",
    ] }
    # CloudWatch.13: route tables; CloudWatch.14: VPCs; and the plan's VPC Block
    # Public Access exclusions (step 2.0's declarative policy)
    vpc = { "ec2.amazonaws.com" = [
      "CreateRoute", "CreateRouteTable", "ReplaceRoute", "ReplaceRouteTableAssociation",
      "DeleteRouteTable", "DeleteRoute", "DisassociateRouteTable", "CreateVpc",
      "DeleteVpc", "ModifyVpcAttribute", "AcceptVpcPeeringConnection",
      "CreateVpcPeeringConnection", "DeleteVpcPeeringConnection",
      "RejectVpcPeeringConnection", "AttachClassicLinkVpc", "DetachClassicLinkVpc",
      "DisableVpcClassicLink", "EnableVpcClassicLink",
      "CreateVpcBlockPublicAccessExclusion", "ModifyVpcBlockPublicAccessExclusion",
      "DeleteVpcBlockPublicAccessExclusion", "ModifyVpcBlockPublicAccessOptions",
    ] }
    # CloudWatch.3 and CloudWatch.6: every console sign-in, so sign-ins without MFA and
    # failed ones are both searchable; and every SAML session (the break-glass role's
    # CLI sessions, step 2.1b decision 8)
    signin = {
      "signin.amazonaws.com" = ["ConsoleLogin"]
      "sts.amazonaws.com"    = ["AssumeRoleWithSAML"]
    }
  }

  security_event_patterns = merge(
    {
      for kind, sources in local.cloudtrail_events : kind => jsonencode({
        detail = {
          "$or" = [for source, names in sources : { eventSource = [source], eventName = names }]
        }
      })
    },
    {
      # CloudWatch.1: any use of a root user, apart from AWS's own service events
      root = jsonencode({
        detail = {
          userIdentity = { type = ["Root"] }
          eventType    = [{ "anything-but" = "AwsServiceEvent" }]
        }
      })
      # CloudWatch.2: refused calls, reads included (read_only_kinds)
      unauthorized = jsonencode({
        detail = {
          errorCode = [{ wildcard = "*UnauthorizedOperation" }, { prefix = "AccessDenied" }]
        }
      })
    },
  )
}

# --- The event bus in Security Tooling, us-east-1 ---

resource "aws_cloudwatch_event_bus" "security_events" {
  provider = aws.security

  name        = local.security_events_bus_name
  description = "Security events from every account, sent to Loki's security tenant through Firehose (step 7.15)"
}

data "aws_iam_policy_document" "security_events_bus" {
  provider = aws.security

  statement {
    sid       = "OrganizationForwardsSecurityEvents"
    actions   = ["events:PutEvents"]
    resources = [aws_cloudwatch_event_bus.security_events.arn]
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalOrgID"
      values   = [data.aws_organizations_organization.alerts.id]
    }
    # Only the seven accounts' forwarding roles (modules/security-event-forwarding)
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values = [
        for code in ["security", "mgmt", "logs", "shared", "onprem", "backup", "policytest"] :
        "arn:aws:iam::${var.account_ids[code]}:role/rl-${code}-security-event-forwarding"
      ]
    }
  }
}

resource "aws_cloudwatch_event_bus_policy" "security_events" {
  provider = aws.security

  event_bus_name = aws_cloudwatch_event_bus.security_events.name
  policy         = data.aws_iam_policy_document.security_events_bus.json
}

# --- Forwarding from every account and Region ---

module "security_events_security" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.security }

  account_code    = "security"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
  guardduty       = true
}

# The management account also from us-east-2, where a root sign-in can be recorded and
# SCPs do not reach it (alerts.tf)
module "security_events_mgmt" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.mgmt }

  account_code    = "mgmt"
  target_bus_arn  = local.security_events_bus_arn
  regions         = ["us-east-1", "us-east-2", "us-west-2"]
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

module "security_events_logs" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.logs }

  account_code    = "logs"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

module "security_events_shared" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.shared }

  account_code    = "shared"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

module "security_events_onprem" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.onprem }

  account_code    = "onprem"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

module "security_events_backup" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.backup }

  account_code    = "backup"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

module "security_events_policytest" {
  source    = "./modules/security-event-forwarding"
  providers = { aws = aws.policytest }

  account_code    = "policytest"
  target_bus_arn  = local.security_events_bus_arn
  regions         = local.regions
  patterns        = local.security_event_patterns
  read_only_kinds = ["unauthorized"]
}

# --- Firehose's access key, in Security Tooling ---

# Firehose reads the key from Secrets Manager as {"api_key": "<key>"} and copies it into
# the X-Amz-Firehose-Access-Key header. OpenTofu writes a placeholder; the hand-off sets
# the real value (the Cloudflare service token's JSON, or a random key if Access is
# bypassed for this hostname) with put-secret-value, so the value is never in the state.
# Alloy holds the same value through rl/onprem/logging-aws/firehose-access-key
# (envs/onprem). Until the value is set, Alloy refuses every delivery and Firehose keeps
# the records in the failed-records bucket.
#
# PENDING the operator: the secret's key is decision 7 of the step 7.15 spec
# (cryptography), built as option A, the AWS managed key aws/secretsmanager; under B it
# takes decision 5's key, alias/rl-org-security-events, and the skip below goes.
resource "aws_secretsmanager_secret" "firehose_access_key" {
  # checkov:skip=CKV_AWS_149:PENDING the operator, step 7.15 spec decision 7 (cryptography), built as option A, the AWS managed key aws/secretsmanager. Requirement: Firehose reads its HTTP endpoint access key only from Secrets Manager; the secret holds only that key. Controls: IAM limits reads to Firehose's role and the account's administrators, the managed key is used only through Secrets Manager in this account, the resource control policies, CloudTrail
  # checkov:skip=CKV2_AWS_57:PENDING the operator, step 7.15 spec (no decision records it yet): no record accepts this secret without automatic rotation or sets its interval (ADR 1061's table does not list it; decision 1 leaves "rotating the access key with the other secrets" for later). Requirement as built: Alloy holds the same value through rl/onprem/logging-aws/firehose-access-key, so a rotation function changing only this copy would make Alloy refuse every delivery; used only for rl/org/security-events/firehose-access-key; limited by IAM reads only by Firehose's role and the account's administrators, and CloudTrail recording every read
  provider = aws.security

  name        = "rl/org/security-events/firehose-access-key"
  description = "The access key Firehose rl-org-security-events sends to Alloy on rl-onprem (step 7.15; set by hand)"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "firehose_access_key" {
  provider = aws.security

  secret_id     = aws_secretsmanager_secret.firehose_access_key.id
  secret_string = jsonencode({ api_key = "unset" })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# --- Firehose's failed records, and its error log ---

# No server access logging yet: its S3.9 treatment waits on the step 7.15 spec's
# decision 3, pending the operator (B, the recommendation, adds an access-log bucket in
# Security Tooling and sets access_logging here).
module "security_events_failed" {
  source    = "../../modules/s3-bucket"
  providers = { aws = aws.security }

  name            = "rl-org-security-events-failed-${random_string.trail_suffix.result}"
  expiration_days = 30
}

# The log group's key (CloudWatch Logs' own encryption, no customer managed key) is
# pending the operator: the step 7.15 spec's decision 5.
resource "aws_cloudwatch_log_group" "firehose" {
  # checkov:skip=CKV_AWS_158:Pending the operator (step 7.15 spec, decision 5): CloudWatch Logs encrypts every log group at rest; a customer managed key is option B
  provider = aws.security

  name              = "/rl/org/firehose/security-events"
  retention_in_days = 365
}

resource "aws_cloudwatch_log_stream" "firehose" {
  provider = aws.security

  name           = "http-endpoint-delivery"
  log_group_name = aws_cloudwatch_log_group.firehose.name
}

# --- The Firehose stream ---

data "aws_iam_policy_document" "firehose_trust" {
  provider = aws.security

  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_ids["security"]]
    }
  }
}

data "aws_iam_policy_document" "firehose" {
  provider = aws.security

  statement {
    sid = "FailedRecords"
    actions = [
      "s3:AbortMultipartUpload", "s3:GetBucketLocation", "s3:GetObject",
      "s3:ListBucket", "s3:ListBucketMultipartUploads", "s3:PutObject",
    ]
    resources = [module.security_events_failed.arn, "${module.security_events_failed.arn}/*"]
  }

  statement {
    sid       = "AccessKey"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.firehose_access_key.arn]
  }

  statement {
    sid       = "ErrorLog"
    actions   = ["logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.firehose.arn}:log-stream:*"]
  }
}

resource "aws_iam_role" "firehose" {
  provider = aws.security

  name               = "rl-security-firehose-delivery"
  description        = "Firehose rl-org-security-events reads its access key and writes failed records and errors"
  assume_role_policy = data.aws_iam_policy_document.firehose_trust.json
}

resource "aws_iam_role_policy" "firehose" {
  provider = aws.security

  name   = "delivery"
  role   = aws_iam_role.firehose.id
  policy = data.aws_iam_policy_document.firehose.json
}

# The stream's key (an AWS owned key, no customer managed key) is pending the operator:
# the step 7.15 spec's decision 5.
resource "aws_kinesis_firehose_delivery_stream" "security_events" {
  # checkov:skip=CKV_AWS_241:Pending the operator (step 7.15 spec, decision 5): an AWS owned key at rest; a customer managed key is option B
  provider = aws.security

  name        = local.security_events_bus_name
  destination = "http_endpoint"

  server_side_encryption {
    enabled  = true
    key_type = "AWS_OWNED_CMK"
  }

  http_endpoint_configuration {
    url      = local.security_events_url
    name     = "rl-onprem Alloy logging-aws"
    role_arn = aws_iam_role.firehose.arn
    # Small and frequent: the acceptance test expects an event in Loki within 15 minutes
    buffering_size     = 1
    buffering_interval = 60
    retry_duration     = 3600
    s3_backup_mode     = "FailedDataOnly"

    secrets_manager_configuration {
      enabled    = true
      secret_arn = aws_secretsmanager_secret.firehose_access_key.arn
      role_arn   = aws_iam_role.firehose.arn
    }

    request_configuration {
      content_encoding = "NONE"
    }

    s3_configuration {
      role_arn           = aws_iam_role.firehose.arn
      bucket_arn         = module.security_events_failed.arn
      compression_format = "GZIP"
    }

    cloudwatch_logging_options {
      enabled         = true
      log_group_name  = aws_cloudwatch_log_group.firehose.name
      log_stream_name = aws_cloudwatch_log_stream.firehose.name
    }
  }

  depends_on = [aws_iam_role_policy.firehose]
}

# --- The bus's one rule: everything on it goes to Firehose ---

data "aws_iam_policy_document" "security_events_target_trust" {
  provider = aws.security

  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_ids["security"]]
    }
  }
}

data "aws_iam_policy_document" "security_events_target" {
  provider = aws.security

  statement {
    actions   = ["firehose:PutRecord", "firehose:PutRecordBatch"]
    resources = [aws_kinesis_firehose_delivery_stream.security_events.arn]
  }
}

resource "aws_iam_role" "security_events_target" {
  provider = aws.security

  name               = "rl-security-events-firehose"
  description        = "EventBridge sends the rl-org-security-events bus's events to Firehose"
  assume_role_policy = data.aws_iam_policy_document.security_events_target_trust.json
}

resource "aws_iam_role_policy" "security_events_target" {
  provider = aws.security

  name   = "put-record"
  role   = aws_iam_role.security_events_target.id
  policy = data.aws_iam_policy_document.security_events_target.json
}

resource "aws_cloudwatch_event_rule" "security_events" {
  provider = aws.security

  name           = "rl-org-security-events-firehose"
  description    = "Every event on the bus to Firehose rl-org-security-events (step 7.15)"
  event_bus_name = aws_cloudwatch_event_bus.security_events.name
  event_pattern  = jsonencode({ source = [{ wildcard = "*" }] })
}

resource "aws_cloudwatch_event_target" "security_events" {
  provider = aws.security

  rule           = aws_cloudwatch_event_rule.security_events.name
  event_bus_name = aws_cloudwatch_event_bus.security_events.name
  arn            = aws_kinesis_firehose_delivery_stream.security_events.arn
  role_arn       = aws_iam_role.security_events_target.arn
}
