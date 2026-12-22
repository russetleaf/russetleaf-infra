# GuardDuty (Phase 1 step 2.1b spec, decision 4): GuardDutyProtectionPlans, an
# Organizations policy of the GuardDuty type, created by Security Tooling ("Only the
# delegated administrator account can create and manage GuardDuty policies"), in Region
# blocks for us-east-1 and us-west-2 only, with no default block, which would enable
# GuardDuty in every Region: foundational detection and S3 Protection on ("foundational
# must be enabled if any other feature in that same block is enabled"), every other
# plan off. It "automatically enables the specified GuardDuty protection plans for all
# member accounts within that scope". Attached to the Policy Staging OU first; the
# real OUs follow once its accounts show the plans as policy-managed.

data "aws_organizations_organization" "full" {
  provider = aws.security
}

data "aws_organizations_organizational_units" "root" {
  provider = aws.security

  parent_id = data.aws_organizations_organization.full.roots[0].id
}

locals {
  policy_staging_ou_id = one([for ou in data.aws_organizations_organizational_units.root.children : ou.id if ou.name == "Policy Staging"])
}

resource "aws_organizations_policy" "guardduty_protection_plans" {
  provider = aws.security

  name        = "GuardDutyProtectionPlans"
  description = "GuardDuty in us-east-1 and us-west-2: foundational detection and S3 Protection on, every other plan off (step 2.1b)"
  type        = "GUARDDUTY_POLICY"
  content     = file("${path.module}/policies/guardduty-protection-plans.json")
}

resource "aws_organizations_policy_attachment" "guardduty_policy_staging" {
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans.id
  target_id = local.policy_staging_ou_id
}

# Step 2.1b's rollout, stage 1 of 3 (envs/org's rollout.tf): one account in each real
# OU, before the OUs
resource "aws_organizations_policy_attachment" "guardduty_rollout_trial" {
  for_each = toset(["backup", "logs", "onprem"])
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans.id
  target_id = var.account_ids[each.key]
}

# Stage 2 of 3: the root, so every account, the management account included (its
# service-linked role exists, which the policy needs there), gets the same plans
resource "aws_organizations_policy_attachment" "guardduty_root" {
  provider = aws.security

  policy_id = aws_organizations_policy.guardduty_protection_plans.id
  target_id = data.aws_organizations_organization.full.roots[0].id
}
