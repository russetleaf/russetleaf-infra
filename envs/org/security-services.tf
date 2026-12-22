# What the organization's security services need from the management account (Phase 1
# step 2.1b spec): the delegation policy that lets Security Tooling manage the GuardDuty
# and Security Hub CSPM organization policies.
#
# The service-linked roles GuardDuty's and Security Hub CSPM's policies need in the
# management account are not declared here: enabling trusted access creates them
# ("The following service-linked roles are automatically created in your
# organization's management account when you enable trusted access",
# AWSServiceRoleForAmazonGuardDuty and AWSServiceRoleForSecurityHub, AWS Organizations
# User Guide), so declaring them as well would race that call and fail.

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
  # checkov:skip=CKV_AWS_356:Only the organization-structure reads are on "*", as in AWS's own delegation example; the policy actions are limited by Resource and organizations:PolicyType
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
