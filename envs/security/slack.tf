# Amazon Q Developer in chat applications posts the alert topics to Slack (Phase 1
# step 2.1b spec, decision 5): #rl-security gets both topics, #rl-critical the critical
# one. The Slack workspace is authorized once in the console first ("To provide the
# required Slack workspace ID, you must perform the initial authorization flow with
# Slack in the Amazon Q Developer in chat applications console"; Slack and outside
# monitoring setup guide, Part 8); until then slack_team_id is empty and nothing here
# is created. The service's API has no us-east-1 endpoint, so the configurations are
# in us-west-2, which the Region SCP allows; the topics they read stay in us-east-1.

variable "slack_team_id" {
  description = "The Slack workspace's ID (T…), from the Amazon Q Developer console's Workspace details; empty until the workspace is authorized."
  type        = string
  default     = ""
}

variable "slack_channel_ids" {
  description = "The IDs (C…) of the private channels rl-security and rl-critical, by key security and critical."
  type        = map(string)
  default     = {}
}

locals {
  slack_enabled = var.slack_team_id != ""

  slack_channels = local.slack_enabled ? {
    security = ["rl-org-security-findings", "rl-org-critical-findings"]
    critical = ["rl-org-critical-findings"]
  } : {}
}

# The channels' role: what a channel member could do, which the AWSDenyAll guardrail
# then limits to nothing, so the channels only receive alerts. Its permissions are
# AWS's "Notification permissions" template (AWS-Chatbot-NotificationsOnly-Policy:
# cloudwatch Describe, Get and List)
data "aws_iam_policy_document" "chat_trust" {
  provider = aws.security
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["chatbot.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "chat_notifications" {
  provider = aws.security
  # checkov:skip=CKV_AWS_356:Requirement: the Amazon Q Developer channel role carries AWS's Notification permissions template, CloudWatch Describe, Get and List on "*" (step 2.1b spec, decision 5); used only for rl-security-chat-notifications, the security alert channels' role; limited by the AWSDenyAll guardrail on each channel configuration, the chat applications policy allowing only private channels and channel roles, and read-only actions
  statement {
    actions   = ["cloudwatch:Describe*", "cloudwatch:Get*", "cloudwatch:List*"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "chat" {
  count    = local.slack_enabled ? 1 : 0
  provider = aws.security

  name               = "rl-security-chat-notifications"
  description        = "Amazon Q Developer channel role for the security alert channels; notifications only"
  assume_role_policy = data.aws_iam_policy_document.chat_trust.json
}

resource "aws_iam_role_policy" "chat" {
  count    = local.slack_enabled ? 1 : 0
  provider = aws.security

  name   = "notifications-only"
  role   = aws_iam_role.chat[0].id
  policy = data.aws_iam_policy_document.chat_notifications.json
}

resource "aws_chatbot_slack_channel_configuration" "alerts" {
  for_each = local.slack_channels
  provider = aws.security

  region             = "us-west-2"
  configuration_name = "rl-${each.key}"
  iam_role_arn       = aws_iam_role.chat[0].arn
  slack_team_id      = var.slack_team_id
  slack_channel_id   = var.slack_channel_ids[each.key]
  sns_topic_arns     = [for t in each.value : aws_sns_topic.alerts[t].arn]
  logging_level      = "ERROR"

  # The default guardrail is AdministratorAccess; AWSDenyAll keeps anything from being
  # run in AWS from Slack (decision 5)
  guardrail_policy_arns = ["arn:aws:iam::aws:policy/AWSDenyAll"]
}
