# The chat applications policy (Phase 1 step 2.1b spec, decision 5): Amazon Q Developer
# in chat applications only for the project's Slack workspace, private channels and
# channel roles; Microsoft Teams, Chime and any new chat application disabled. The
# top-level default sits under "chatbot", as the syntax reference and AWS's other
# examples place it ("Under chatbot, there is a default block"). "Chat applications
# policies are validated at runtime", so a wrong workspace ID would block Security
# Tooling's own configurations; it is created once the workspace is authorized and
# its ID is in org.tfvars, on Policy Staging first.

resource "aws_organizations_policy" "chat_applications" {
  count = var.slack_team_id != "" ? 1 : 0

  name        = "AllowSlackPrivateChannelRoles"
  description = "Amazon Q Developer in chat applications: the project's Slack workspace, private channels and channel roles only"
  type        = "CHATBOT_POLICY"
  content = jsonencode(jsondecode(templatefile("${path.module}/policies/chat-applications.json.tftpl", {
    slack_team_id = var.slack_team_id
  })))
}

resource "aws_organizations_policy_attachment" "chat_applications_policy_staging" {
  count = var.slack_team_id != "" ? 1 : 0

  policy_id = aws_organizations_policy.chat_applications[0].id
  target_id = aws_organizations_organizational_unit.this["policy_staging"].id
}

# Rollout, stage 1 of 3: Security Tooling, the only account with channel
# configurations, so the trial shows whether the policy leaves them working; then the
# root (stage 2), then this attachment removed (stage 3)
resource "aws_organizations_policy_attachment" "chat_applications_trial" {
  count = var.slack_team_id != "" ? 1 : 0

  policy_id = aws_organizations_policy.chat_applications[0].id
  target_id = aws_organizations_account.this["russetleaf-security-tooling"].id
}

# Rollout, stage 2 of 3: the root, so every account, the management account included
# ("Chat applications policy ... Affects management account: Yes")
resource "aws_organizations_policy_attachment" "chat_applications_root" {
  count = var.slack_team_id != "" ? 1 : 0

  policy_id = aws_organizations_policy.chat_applications[0].id
  target_id = aws_organizations_organization.this.roots[0].id
}
