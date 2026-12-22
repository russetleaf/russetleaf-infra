# One account's alert forwarding to Security Tooling's us-east-1 event bus (Phase 1
# step 2.1b spec, decision 8): console sign-ins by the break-glass permission set or a
# root user from each given Region, and, in Security Tooling's other Regions, its
# GuardDuty findings. "EventBridge now requires all new cross account event bus targets
# to add IAM roles", and "If the sender account inherits permissions to send events
# from an AWS Organization, the sender account also must have an IAM role".

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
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
  name               = "rl-${var.account_code}-alert-forwarding"
  description        = "EventBridge forwards security alerts to Security Tooling's event bus"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "forward" {
  name   = "put-events"
  role   = aws_iam_role.forward.id
  policy = data.aws_iam_policy_document.put_events.json
}

locals {
  patterns = merge(
    { signin = var.signin_pattern },
    var.guardduty ? {
      guardduty = jsonencode({
        source        = ["aws.guardduty"]
        "detail-type" = ["GuardDuty Finding"]
        detail        = { severity = [{ numeric = [">=", 4] }] }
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
  name          = "rl-${var.account_code}-forward-${each.value.kind}"
  description   = "Forwards ${each.value.kind} alerts to Security Tooling's us-east-1 event bus"
  event_pattern = each.value.pattern
}

resource "aws_cloudwatch_event_target" "forward" {
  for_each = local.rules

  region   = each.value.region
  rule     = aws_cloudwatch_event_rule.forward[each.key].name
  arn      = var.target_bus_arn
  role_arn = aws_iam_role.forward.arn
}
