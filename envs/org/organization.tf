# The Organization, created in the console (setup guide, Part 2), imported here.
# Policy types and service access are added by the changes that need them.

resource "aws_organizations_organization" "this" {
  feature_set = "ALL"

  # Trusted access is enabled before the policy types that need it, in its own apply:
  # AWS says "You must enable trusted access for Amazon EC2" for its declarative
  # policies, and "Enabling the tag policy type does not enable trusted access"
  aws_service_access_principals = [
    "access-analyzer.amazonaws.com",          # delegated administrator (delegated-admins.tf)
    "account.amazonaws.com",                  # alternate contacts on member accounts (contacts.tf)
    "cloudtrail.amazonaws.com",               # delegated administrator
    "config-multiaccountsetup.amazonaws.com", # delegated administrator
    "config.amazonaws.com",                   # delegated administrator
    "ec2.amazonaws.com",                      # declarative policies for EC2
    "guardduty.amazonaws.com",                # delegated administrator (step 2.1b)
    "iam.amazonaws.com",                      # centralized root access for member accounts
    "securityhub.amazonaws.com",              # delegated administrator (step 2.1b)
    "sso.amazonaws.com",
    "tagpolicies.tag.amazonaws.com", # organization-wide tag compliance reports
  ]

  # Step 2.1b adds the GuardDuty (which also ends GuardDuty's Regional auto-enable,
  # "even before you attach a policy"), chat applications and S3 policy types, after
  # the trusted access GuardDuty's needs ("To enable GUARDDUTY_POLICY,
  # aws_service_access_principals must include guardduty.amazonaws.com")
  enabled_policy_types = [
    "AISERVICES_OPT_OUT_POLICY",
    "CHATBOT_POLICY",
    "DECLARATIVE_POLICY_EC2",
    "GUARDDUTY_POLICY",
    "RESOURCE_CONTROL_POLICY",
    "S3_POLICY",
    "SERVICE_CONTROL_POLICY",
    "TAG_POLICY",
  ]

  # Temporary (improvement I1-27; step 2.1b spec, decision 11): the AWS CLI enables
  # SECURITYHUB_CSPM_POLICY, which provider 6.75.0 cannot list here (it validates the
  # types against an AWS library that predates it), so without this a later apply would
  # switch that type off again. While it is here, this list cannot change through
  # OpenTofu; I1-27 adds the type to the list and removes this.
  lifecycle {
    ignore_changes = [enabled_policy_types]
  }
}

# Centralized root access (ADR 1019): enabled before any member account exists, so
# the accounts are created without root credentials; root tasks in a member account
# use a short root session from the management account (aws sts assume-root).
resource "aws_iam_organizations_features" "root_access" {
  enabled_features = [
    "RootCredentialsManagement",
    "RootSessions",
  ]

  depends_on = [aws_organizations_organization.this]
}

# The OUs (ADR 1019): Security, Infrastructure and Workloads from the Security
# Reference Architecture, and the procedural Policy Staging and Suspended OUs from
# AWS's guide "Organizing your AWS environment using multiple accounts".
locals {
  organizational_units = {
    infrastructure = "Infrastructure"
    policy_staging = "Policy Staging"
    security       = "Security"
    suspended      = "Suspended"
    workloads      = "Workloads"
  }
}

resource "aws_organizations_organizational_unit" "this" {
  for_each = local.organizational_units

  name      = each.value
  parent_id = aws_organizations_organization.this.roots[0].id
}

# Created by the console with the Organization, and not attached anywhere yet; it is
# attached to the Policy Staging OU first, then the real OUs, with the other SCPs.
resource "aws_organizations_policy" "deny_leave_and_close_account" {
  name        = "DenyLeaveAndCloseAccount"
  description = "Prevents member accounts from leaving the organization and self closure"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.module}/policies/deny-leave-and-close-account.json")
}
