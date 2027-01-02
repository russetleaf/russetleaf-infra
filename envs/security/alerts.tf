# The alerts (Phase 1 step 2.1b spec, "Alerts"; decisions 5 and 8): GuardDuty findings
# (medium and above) and Security Hub CSPM control findings (critical and high), and
# every console sign-in by the break-glass permission set or the management account's
# root user, through EventBridge in Security Tooling to two SNS topics, which Amazon Q
# Developer in chat applications posts to #rl-security and #rl-critical.
#
# Where the events arrive:
# - GuardDuty: "EventBridge rules in your administrator account will trigger based on
#   applicable findings from your member accounts", in each Region, so Security
#   Tooling's us-west-2 bus forwards its GuardDuty findings to us-east-1.
# - Security Hub CSPM: "In an aggregation Region, the event feed includes events for
#   findings from the aggregation Region and the linked Regions" (us-east-1).
# - Sign-ins: recorded in the account signed in to (decision 8); a root sign-in "in one
#   of the following Regions: us-east-1, us-east-2, or us-west-2". Each account
#   forwards its own to Security Tooling's us-east-1 bus; the management account also
#   from us-east-2, where SCPs do not reach it.

locals {
  alert_bus_arn = "arn:aws:events:us-east-1:${var.account_ids["security"]}:event-bus/default"

  # A console sign-in by the break-glass permission set's role, or by a root user.
  # Matched on the CloudTrail record's own fields, not detail-type, which AWS's pages
  # spell three ways ("AWS Console Signin via CloudTrail", "AWS Console Sign In via
  # CloudTrail", "AWS API Call via CloudTrail"): a rule on the first missed the first
  # break-glass test (2026-12-22)
  signin_pattern = jsonencode({
    detail = {
      eventSource = ["signin.amazonaws.com"]
      eventName   = ["ConsoleLogin"]
      "$or" = [
        { userIdentity = { type = ["Root"] } },
        { userIdentity = { sessionContext = { sessionIssuer = { userName = [{ prefix = "AWSReservedSSO_break-glass_" }] } } } },
      ]
    }
  })
}

data "aws_organizations_organization" "alerts" {
  provider = aws.security

  return_organization_only = true
}

# --- The topics and their key, in Security Tooling, us-east-1 ---

# "AWS managed service keys don't allow you to modify access policies, so you will
# need AWS KMS/CMK for encrypted SNS topics"
data "aws_iam_policy_document" "alerts_key" {
  provider = aws.security
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); a customer managed key is needed because AWS managed service keys do not allow their access policies to be changed for encrypted SNS topics (AWS, quoted above; step 7.15 spec); used only for alias/rl-org-alerts, the two security alert topics' key; limited by EventBridge's and Amazon Q Developer's service principals to kms:Decrypt and kms:GenerateDataKey* only, with no source conditions, which AWS does not support for EventBridge to encrypted topics, IAM in Security Tooling, and yearly rotation and a 30-day deletion window
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); a customer managed key is needed because AWS managed service keys do not allow their access policies to be changed for encrypted SNS topics (AWS, quoted above; step 7.15 spec); used only for alias/rl-org-alerts, the two security alert topics' key; limited by EventBridge's and Amazon Q Developer's service principals to kms:Decrypt and kms:GenerateDataKey* only, with no source conditions, which AWS does not support for EventBridge to encrypted topics, IAM in Security Tooling, and yearly rotation and a 30-day deletion window
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); a customer managed key is needed because AWS managed service keys do not allow their access policies to be changed for encrypted SNS topics (AWS, quoted above; step 7.15 spec); used only for alias/rl-org-alerts, the two security alert topics' key; limited by EventBridge's and Amazon Q Developer's service principals to kms:Decrypt and kms:GenerateDataKey* only, with no source conditions, which AWS does not support for EventBridge to encrypted topics, IAM in Security Tooling, and yearly rotation and a 30-day deletion window
  statement {
    sid       = "AccountRoot"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.account_ids["security"]}:root"]
    }
  }

  # The Amazon SNS Developer Guide: "Adding the aws:SourceAccount, aws:SourceArn,
  # and aws:SourceOrgID to a AWS KMS policy is not supported for
  # EventBridge-to-encrypted topics."
  # (https://docs.aws.amazon.com/sns/latest/dg/sns-key-management.html).
  statement {
    sid       = "EventBridgePublishes"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }

  # Amazon Q Developer reads the messages it posts
  statement {
    sid       = "ChatApplicationsReads"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["chatbot.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "alerts" {
  provider = aws.security

  description             = "Security alert topics"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.alerts_key.json
}

resource "aws_kms_alias" "alerts" {
  provider = aws.security

  name          = "alias/rl-org-alerts"
  target_key_id = aws_kms_key.alerts.key_id
}

resource "aws_sns_topic" "alerts" {
  for_each = toset(["rl-org-security-findings", "rl-org-critical-findings"])
  provider = aws.security

  name              = each.key
  kms_master_key_id = aws_kms_key.alerts.arn
}

data "aws_iam_policy_document" "alerts_topic" {
  for_each = aws_sns_topic.alerts
  provider = aws.security

  statement {
    sid       = "EventBridgePublishes"
    actions   = ["sns:Publish"]
    resources = [each.value.arn]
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

resource "aws_sns_topic_policy" "alerts" {
  for_each = aws_sns_topic.alerts
  provider = aws.security

  arn    = each.value.arn
  policy = data.aws_iam_policy_document.alerts_topic[each.key].json
}

# --- Security Tooling's us-east-1 bus receives the other accounts' sign-ins ---

data "aws_iam_policy_document" "alert_bus" {
  provider = aws.security

  statement {
    sid       = "OrganizationForwardsSignins"
    actions   = ["events:PutEvents"]
    resources = [local.alert_bus_arn]
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalOrgID"
      values   = [data.aws_organizations_organization.alerts.id]
    }
  }
}

resource "aws_cloudwatch_event_bus_policy" "alert_bus" {
  provider = aws.security

  event_bus_name = "default"
  policy         = data.aws_iam_policy_document.alert_bus.json
}

# --- The rules in Security Tooling, us-east-1 ---

locals {
  alert_rules = {
    # Medium and above: GuardDuty's severities 4.0 to 10.0
    guardduty = {
      description = "GuardDuty findings, medium severity and above"
      pattern = jsonencode({
        source        = ["aws.guardduty"]
        "detail-type" = ["GuardDuty Finding"]
        detail        = { severity = [{ numeric = [">=", 4] }] }
      })
      topics = ["rl-org-security-findings"]
    }
    guardduty_critical = {
      description = "GuardDuty findings, critical severity (9.0 and above)"
      pattern = jsonencode({
        source        = ["aws.guardduty"]
        "detail-type" = ["GuardDuty Finding"]
        detail        = { severity = [{ numeric = [">=", 9] }] }
      })
      topics = ["rl-org-critical-findings"]
    }
    # Security Hub CSPM's own control findings only, so GuardDuty's findings, which
    # also reach Security Hub CSPM, do not post twice
    securityhub = {
      description = "Security Hub CSPM control findings, critical and high"
      pattern = jsonencode({
        source        = ["aws.securityhub"]
        "detail-type" = ["Security Hub Findings - Imported"]
        detail = { findings = {
          ProductName = ["Security Hub"]
          Severity    = { Label = ["CRITICAL", "HIGH"] }
          Compliance  = { Status = ["FAILED"] }
          RecordState = ["ACTIVE"]
          Workflow    = { Status = ["NEW"] }
        } }
      })
      topics = ["rl-org-security-findings"]
    }
    securityhub_critical = {
      description = "Security Hub CSPM control findings, critical"
      pattern = jsonencode({
        source        = ["aws.securityhub"]
        "detail-type" = ["Security Hub Findings - Imported"]
        detail = { findings = {
          ProductName = ["Security Hub"]
          Severity    = { Label = ["CRITICAL"] }
          Compliance  = { Status = ["FAILED"] }
          RecordState = ["ACTIVE"]
          Workflow    = { Status = ["NEW"] }
        } }
      })
      topics = ["rl-org-critical-findings"]
    }
    signin = {
      description = "Console sign-ins by the break-glass permission set or a root user"
      pattern     = local.signin_pattern
      topics      = ["rl-org-security-findings", "rl-org-critical-findings"]
    }
  }

  alert_targets = merge([
    for rule, r in local.alert_rules : {
      for topic in r.topics : "${rule}/${topic}" => { rule = rule, topic = topic }
    }
  ]...)
}

resource "aws_cloudwatch_event_rule" "alerts" {
  for_each = local.alert_rules
  provider = aws.security

  name          = "rl-org-alert-${replace(each.key, "_", "-")}"
  description   = each.value.description
  event_pattern = each.value.pattern
}

resource "aws_cloudwatch_event_target" "alerts" {
  for_each = local.alert_targets
  provider = aws.security

  rule = aws_cloudwatch_event_rule.alerts[each.value.rule].name
  arn  = aws_sns_topic.alerts[each.value.topic].arn
}

# --- Forwarding: Security Tooling's us-west-2 GuardDuty findings and sign-ins, and
# every other account's sign-ins, to Security Tooling's us-east-1 bus ---

module "forward_security" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.security }

  account_code   = "security"
  target_bus_arn = local.alert_bus_arn
  regions        = ["us-west-2"]
  signin_pattern = local.signin_pattern
  guardduty      = true
}

module "forward_mgmt" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.mgmt }

  account_code   = "mgmt"
  target_bus_arn = local.alert_bus_arn
  regions        = ["us-east-1", "us-east-2", "us-west-2"]
  signin_pattern = local.signin_pattern
}

module "forward_logs" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.logs }

  account_code   = "logs"
  target_bus_arn = local.alert_bus_arn
  regions        = local.regions
  signin_pattern = local.signin_pattern
}

module "forward_shared" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.shared }

  account_code   = "shared"
  target_bus_arn = local.alert_bus_arn
  regions        = local.regions
  signin_pattern = local.signin_pattern
}

module "forward_onprem" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.onprem }

  account_code   = "onprem"
  target_bus_arn = local.alert_bus_arn
  regions        = local.regions
  signin_pattern = local.signin_pattern
}

module "forward_backup" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.backup }

  account_code   = "backup"
  target_bus_arn = local.alert_bus_arn
  regions        = local.regions
  signin_pattern = local.signin_pattern
}

module "forward_policytest" {
  source    = "./modules/alert-forwarding"
  providers = { aws = aws.policytest }

  account_code   = "policytest"
  target_bus_arn = local.alert_bus_arn
  regions        = local.regions
  signin_pattern = local.signin_pattern
}
