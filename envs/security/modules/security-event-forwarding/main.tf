# One account's forwarding of security events to Security Tooling's us-east-1 event
# bus rl-org-security-events, which sends them through Firehose to the security tenant
# of Loki on rl-onprem (Phase 1 step 7.15 spec, decision 1: A). CloudTrail delivers
# each account's management events to that account's own default bus, in the Region
# where they happen (IAM and sign-in events in us-east-1), so every account forwards
# its own from each Region. "EventBridge now requires all new cross account event bus
# targets to add IAM roles"; the same role serves the same-account target in Security
# Tooling.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_caller_identity" "this" {}

# Only EventBridge acting for this account may assume the role
data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.this.account_id]
    }
  }
}

data "aws_iam_policy_document" "put_events" {
  statement {
    actions   = ["events:PutEvents"]
    resources = [var.target_bus_arn]
  }
}

resource "aws_iam_role" "forward" {
  name               = "rl-${var.account_code}-security-event-forwarding"
  description        = "EventBridge forwards security events to Security Tooling's rl-org-security-events bus"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "forward" {
  name   = "put-events"
  role   = aws_iam_role.forward.id
  policy = data.aws_iam_policy_document.put_events.json
}

locals {
  # Every finding, sample findings included ("sample": true), so the acceptance test's
  # `aws guardduty create-sample-findings` reaches Loki; the Slack alerts keep their
  # own severity filter (alerts.tf)
  patterns = merge(
    var.patterns,
    var.guardduty ? {
      guardduty = jsonencode({
        source        = ["aws.guardduty"]
        "detail-type" = ["GuardDuty Finding"]
      })
    } : {},
  )

  rules = merge([
    for region in var.regions : {
      for kind, pattern in local.patterns : "${region}/${kind}" => {
        region  = region
        kind    = kind
        pattern = pattern
      }
    }
  ]...)
}

resource "aws_cloudwatch_event_rule" "forward" {
  for_each = local.rules

  region        = each.value.region
  name          = "rl-${var.account_code}-security-events-${each.value.kind}"
  description   = "Forwards ${each.value.kind} events to Security Tooling's rl-org-security-events bus (step 7.15)"
  event_pattern = each.value.pattern
  # A refused call is often a read (Describe, List), which EventBridge receives only
  # with this state
  state = contains(var.read_only_kinds, each.value.kind) ? "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS" : "ENABLED"
}

resource "aws_cloudwatch_event_target" "forward" {
  for_each = local.rules

  region   = each.value.region
  rule     = aws_cloudwatch_event_rule.forward[each.key].name
  arn      = var.target_bus_arn
  role_arn = aws_iam_role.forward.arn
}
