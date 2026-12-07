# The Organization, created in the console (setup guide, Part 2), imported here.
# Policy types and service access are added by the changes that need them.

resource "aws_organizations_organization" "this" {
  feature_set = "ALL"

  aws_service_access_principals = [
    "sso.amazonaws.com",
  ]

  enabled_policy_types = [
    "SERVICE_CONTROL_POLICY",
  ]
}

# Created by the console with the Organization, and not attached anywhere yet; it is
# attached to the Policy Staging OU first, then the real OUs, with the other SCPs.
resource "aws_organizations_policy" "deny_leave_and_close_account" {
  name        = "DenyLeaveAndCloseAccount"
  description = "Prevents member accounts from leaving the organization and self closure"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.module}/policies/deny-leave-and-close-account.json")
}
