# GuardDuty (Phase 1 step 2.1b spec, decision 4): GuardDutyProtectionPlans, an
# Organizations policy of the GuardDuty type, created by Security Tooling ("Only the
# delegated administrator account can create and manage GuardDuty policies"), in Region
# blocks for us-east-1 and us-west-2 only, with no default block, which would enable
# GuardDuty in every Region: foundational detection ("foundational must be enabled if
# any other feature in that same block is enabled"), S3 Protection and, by the Phase 3
# step 1.6 spec's decision 3 (A, 2026-12-29), RDS Protection's login monitoring, which
# reaches only russetleaf-aws, the one account with a database, and, by the Phase 3
# step 1.4 spec's decision 3 (A, 2026-12-29), EKS Protection's audit-log monitoring,
# which reaches only russetleaf-aws, the one account with a cluster; every other plan off.
# It "automatically enables the specified GuardDuty protection plans for all member
# accounts within that scope". A newly enabled plan is tried on the Policy Staging OU
# first (modules/guardduty-plans): listed in staged_plans below, it stays disabled in
# the root's policy and is enabled by a second policy on Policy Staging only; once the
# Policy Staging accounts show it as policy-managed, it leaves the list.

data "aws_organizations_organization" "full" {
  provider = aws.security
}

data "aws_organizations_organizational_units" "root" {
  provider = aws.security

  parent_id = data.aws_organizations_organization.full.roots[0].id
}

locals {
  policy_staging_ou_id = one([for ou in data.aws_organizations_organizational_units.root.children : ou.id if ou.name == "Policy Staging"])

  # Plans still being tried on Policy Staging, kept off the root until their rollout
  guardduty_staged_plans = ["rds_login_events", "eks_audit_logs"]
}

module "guardduty_plans" {
  source = "../../modules/guardduty-plans"

  target_policy = file("${path.module}/policies/guardduty-protection-plans.json")
  staged_plans  = local.guardduty_staged_plans
}

resource "aws_organizations_policy" "guardduty_protection_plans" {
  provider = aws.security

  name        = "GuardDutyProtectionPlans"
  description = "GuardDuty in us-east-1 and us-west-2, on: ${join(", ", module.guardduty_plans.root_enabled_plans)}; every other plan off (step 2.1b; Phase 3 steps 1.4 and 1.6)"
  type        = "GUARDDUTY_POLICY"
  content     = module.guardduty_plans.root_content
}

# While a plan is staged, Policy Staging gets the target policy, which overrides the
# root's; otherwise it gets the root's policy, as before
resource "aws_organizations_policy" "guardduty_protection_plans_staging" {
  count    = module.guardduty_plans.staging_content == null ? 0 : 1
  provider = aws.security

  name        = "GuardDutyProtectionPlansStaging"
  description = "GuardDuty plans being tried on Policy Staging before the root: ${join(", ", local.guardduty_staged_plans)}"
  type        = "GUARDDUTY_POLICY"
  content     = module.guardduty_plans.staging_content
}

resource "aws_organizations_policy_attachment" "guardduty_policy_staging_trial" {
  count    = length(aws_organizations_policy.guardduty_protection_plans_staging)
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans_staging[0].id
  target_id = local.policy_staging_ou_id
}

resource "aws_organizations_policy_attachment" "guardduty_policy_staging" {
  count    = length(aws_organizations_policy.guardduty_protection_plans_staging) == 0 ? 1 : 0
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans.id
  target_id = local.policy_staging_ou_id
}

moved {
  from = aws_organizations_policy_attachment.guardduty_policy_staging
  to   = aws_organizations_policy_attachment.guardduty_policy_staging[0]
}

# On the root after a trial on one account in each real OU (removed on 2026-12-22), so
# every account, the management account included (its
# service-linked role exists, which the policy needs there), gets the same plans
resource "aws_organizations_policy_attachment" "guardduty_root" {
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans.id
  target_id = data.aws_organizations_organization.full.roots[0].id
}
