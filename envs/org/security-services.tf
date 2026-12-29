# What the organization's security services need from the management account (Phase 1
# step 2.1b spec): the delegation policy that lets Security Tooling manage the GuardDuty
# and Security Hub CSPM organization policies.
#

# The service-linked roles that GuardDuty's and Security Hub CSPM's organization
# policies need in the management account: "A policy cannot enable GuardDuty in the
# organization's management account unless the GuardDuty service-linked role already
# exists in that account", and Security Hub CSPM's declarative policies need
# "AWSServiceRoleForSecurityHub" there. AWS Organizations' pages say enabling trusted
# access creates them, but it did not: neither existed after the first step 2.1b apply
# (checked 2026-12-21), so they are created here, after trusted access. IAM Access
# Analyzer's organization analyzer, created from Security Tooling, also needs its role
# in the management account: "Access Analyzer Service Linked Role is not in the
# organizational management account" (CreateAnalyzer, 2026-12-21).
resource "aws_iam_service_linked_role" "management" {
  for_each = toset(["access-analyzer.amazonaws.com", "guardduty.amazonaws.com", "securityhub.amazonaws.com"])

  aws_service_name = each.key

  depends_on = [aws_organizations_organization.this]
}

locals {
  org_arn_prefix = "arn:aws:organizations::${aws_organizations_organization.this.master_account_id}"
  org_id         = aws_organizations_organization.this.id
}

# The Organizations delegation policy: Security Tooling "cannot create, update, or
# attach GuardDuty organization policies unless the AWS Organizations delegation policy
# also grants it permission to manage the GUARDDUTY_POLICY policy type", and the same
# for Security Hub CSPM's. Built on AWS's example (orgs-policy-delegate): the
# organization's structure readable, and the policy actions limited to these two types
# by organizations:PolicyType and to the Organization's root, OUs, accounts and
# policies by Resource, so the account, OU and root tags stay out of reach. The policy
# ARNs' type segment is not documented for these types, so policy/o-<id>/* is used with
# the condition. No NotAction or NotResource, which Organizations no longer accepts.
data "aws_iam_policy_document" "delegation" {
  # checkov:skip=CKV_AWS_356:Requirement: Security Tooling must read the Organization's structure (Describe and List of the organization, roots, OUs and accounts) to manage the GuardDuty and Security Hub CSPM organization policies, and AWS's own delegation example (orgs-policy-delegate) puts those reads on "*" (step 2.1b spec); used only for those nine read actions, by Security Tooling's account only; limited by the policy actions' Resource (this Organization's root, OUs, accounts and policies) and organizations:PolicyType (GUARDDUTY_POLICY, SECURITYHUB_CSPM_POLICY), which keep the root's, OUs' and accounts' tags out of reach
  statement {
    sid = "ReadOrganizationStructure"
    actions = [
      "organizations:DescribeAccount",
      "organizations:DescribeOrganization",
      "organizations:DescribeOrganizationalUnit",
      "organizations:ListAccounts",
      "organizations:ListAccountsForParent",
      "organizations:ListChildren",
      "organizations:ListOrganizationalUnitsForParent",
      "organizations:ListParents",
      "organizations:ListRoots",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.security_tooling_id}:root"]
    }
  }

  statement {
    sid = "ManageGuardDutyAndSecurityHubCspmPolicies"
    actions = [
      "organizations:AttachPolicy",
      "organizations:CreatePolicy",
      "organizations:DeletePolicy",
      "organizations:DescribeEffectivePolicy",
      "organizations:DescribePolicy",
      "organizations:DetachPolicy",
      "organizations:ListPolicies",
      "organizations:ListPoliciesForTarget",
      "organizations:ListTagsForResource",
      "organizations:ListTargetsForPolicy",
      "organizations:TagResource",
      "organizations:UntagResource",
      "organizations:UpdatePolicy",
    ]
    resources = [
      "${local.org_arn_prefix}:root/${local.org_id}/${aws_organizations_organization.this.roots[0].id}",
      "${local.org_arn_prefix}:ou/${local.org_id}/*",
      "${local.org_arn_prefix}:account/${local.org_id}/*",
      "${local.org_arn_prefix}:policy/${local.org_id}/*",
    ]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.security_tooling_id}:root"]
    }
    condition {
      test     = "StringLikeIfExists"
      variable = "organizations:PolicyType"
      values   = ["GUARDDUTY_POLICY", "SECURITYHUB_CSPM_POLICY"]
    }
  }
}

resource "aws_organizations_resource_policy" "delegation" {
  content = data.aws_iam_policy_document.delegation.json
}
