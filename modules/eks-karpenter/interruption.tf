# The interruption queue rl-<site>-karpenter-interruption and its EventBridge rules
# (step 1.5 spec, "Queue"): SQS with SQS-managed server-side encryption and the
# reference template's 300-second retention, a queue policy admitting only
# events.amazonaws.com and sqs.amazonaws.com, and TLS only.
#
# Which events reach the queue is var.interruption_events, by default
# spot-interruption, scheduled-change and instance-state: decision 2 of the step 1.5
# spec (A, decided 2026-12-29), Karpenter's documented interruption events, with no
# rebalance rule; instance status check failures need no rule, since Karpenter reads
# them with ec2:DescribeInstanceStatus. Each event's pattern is the one in
# Karpenter's reference template at v1.16.0. That template also has a rule for "EC2
# Capacity Reservation Instance Interruption Warning", which the decision does not
# include (the project reserves no capacity); it stays available as
# capacity-reservation-interruption, off by default.

locals {
  queue_name = "${local.site_prefix}-karpenter-interruption"

  event_patterns = {
    spot-interruption = {
      source      = ["aws.ec2"]
      detail-type = ["EC2 Spot Instance Interruption Warning"]
    }
    scheduled-change = {
      source      = ["aws.health"]
      detail-type = ["AWS Health Event"]
    }
    instance-state = {
      source      = ["aws.ec2"]
      detail-type = ["EC2 Instance State-change Notification"]
    }
    rebalance = {
      source      = ["aws.ec2"]
      detail-type = ["EC2 Instance Rebalance Recommendation"]
    }
    capacity-reservation-interruption = {
      source      = ["aws.ec2"]
      detail-type = ["EC2 Capacity Reservation Instance Interruption Warning"]
    }
  }
}

resource "aws_sqs_queue" "interruption" {
  name                      = local.queue_name
  message_retention_seconds = 300
  sqs_managed_sse_enabled   = true
  tags                      = var.tags
}

data "aws_iam_policy_document" "queue" {
  statement {
    sid       = "EventBridgeSends"
    actions   = ["sqs:SendMessage"]
    resources = [local.queue_arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "sqs.amazonaws.com"]
    }
  }

  statement {
    sid       = "DenyHTTP"
    effect    = "Deny"
    actions   = ["sqs:*"]
    resources = [local.queue_arn]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_sqs_queue_policy" "interruption" {
  queue_url = aws_sqs_queue.interruption.id
  policy    = data.aws_iam_policy_document.queue.json
}

resource "aws_cloudwatch_event_rule" "interruption" {
  for_each = var.interruption_events

  name          = "${local.site_prefix}-karpenter-${each.key}"
  description   = "Karpenter's interruption handling on ${var.cluster_name}: ${local.event_patterns[each.key].detail-type[0]} (Phase 3 step 1.5)"
  event_pattern = jsonencode(local.event_patterns[each.key])
  tags          = var.tags
}

resource "aws_cloudwatch_event_target" "interruption" {
  for_each = var.interruption_events

  rule      = aws_cloudwatch_event_rule.interruption[each.key].name
  target_id = "KarpenterInterruptionQueueTarget"
  arn       = aws_sqs_queue.interruption.arn
}
