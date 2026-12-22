# The policies beyond Policy Staging (Phase 1 step 2.0 spec, "Policy rollout"):
# the SCPs and RCPs on the real OUs, and the management policies on the root, which
# also covers the management account, as SCPs and RCPs never do (decision log,
# 2026-12-20). Every policy is attached to Policy Staging first and tested in the
# policy test account (the AWS Organization policy tests setup guide). AWS's guide
# "Organizing Your AWS Environment Using Multiple Accounts" (Policy Staging OU):
# "Once you have tested changes in the Policy Staging OU, we recommend that you
# temporarily associate the policy changes to a single account in the intended OU.
# If the changes are ultimately targeting an OU, apply the changes to the intended
# OU and remove the changes from the account only after you have validated that the
# changes are working as intended." So a new or changed policy reaches the real OUs
# in three changes: attached to one account in each real OU (russetleaf-backup,
# russetleaf-log-archive, russetleaf-onprem) and, for a management policy, to the
# management account; then to the OUs or the root; then removed from the accounts.
# The first rollout did this on 2026-12-20 (russetleaf-infra #41, #42, and the
# change that removed the account attachments).

locals {
  # The real OUs; Policy Staging has its own attachments, and Suspended only DenyAll
  rollout_ous = {
    infrastructure = aws_organizations_organizational_unit.this["infrastructure"].id
    security       = aws_organizations_organizational_unit.this["security"].id
    workloads      = aws_organizations_organizational_unit.this["workloads"].id
  }

  # SCPs still being tried on Policy Staging, kept off the real OUs until their rollout
  # (ProtectLogArchiveBuckets waited here for the trail bucket's Object Lock retention,
  # step 2.1b)
  scps_in_policy_staging_only = []

  rollout_ou_scps = {
    for pair in setproduct(setsubtract(keys(local.policy_staging_scps), local.scps_in_policy_staging_only), keys(local.rollout_ous)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = local.policy_staging_scps[pair[0]]
      target_id = local.rollout_ous[pair[1]]
    }
  }

  rollout_ou_rcps = {
    for pair in setproduct(keys(local.resource_control_policies), keys(local.rollout_ous)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = aws_organizations_policy.rcp[pair[0]].id
      target_id = local.rollout_ous[pair[1]]
    }
  }
}

resource "aws_organizations_policy_attachment" "scp_ou" {
  for_each = local.rollout_ou_scps

  policy_id = each.value.policy_id
  target_id = each.value.target_id
}

resource "aws_organizations_policy_attachment" "rcp_ou" {
  for_each = local.rollout_ou_rcps

  policy_id = each.value.policy_id
  target_id = each.value.target_id
}

resource "aws_organizations_policy_attachment" "management_policy_root" {
  for_each = aws_organizations_policy.management

  policy_id = each.value.id
  target_id = aws_organizations_organization.this.roots[0].id
}

# --- Step 2.1b's rollout, stage 1 of 3: one account in each real OU ---
# ProtectLogArchiveBuckets and BlockS3PublicAccess on russetleaf-backup,
# russetleaf-log-archive and russetleaf-onprem (GuardDutyProtectionPlans the same, in
# envs/security), before the OUs (stage 2) and the removal of these account
# attachments (stage 3).

locals {
  rollout_trial_accounts = {
    backup      = aws_organizations_account.this["russetleaf-backup"].id
    log_archive = aws_organizations_account.this["russetleaf-log-archive"].id
    onprem      = aws_organizations_account.this["russetleaf-onprem"].id
  }

  rollout_trial_policies = {
    protect_log_archive_buckets = aws_organizations_policy.scp["protect_log_archive_buckets"].id
    block_s3_public_access      = aws_organizations_policy.s3_block_public_access.id
  }
}

resource "aws_organizations_policy_attachment" "rollout_trial" {
  for_each = {
    for pair in setproduct(keys(local.rollout_trial_policies), keys(local.rollout_trial_accounts)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = local.rollout_trial_policies[pair[0]]
      target_id = local.rollout_trial_accounts[pair[1]]
    }
  }

  policy_id = each.value.policy_id
  target_id = each.value.target_id
}

# --- Step 2.1b's rollout, stage 2 of 3: the OUs ---
# BlockS3PublicAccess on the real OUs and the management account, which no OU holds
# and which the S3 policy type does affect ("Affects management account: Yes"); not
# the root, so russetleaf-policy-test keeps its own setting for step 2.0's RCP test
# (spec, decision 9). ProtectLogArchiveBuckets reaches the real OUs through scp_ou
# above.
resource "aws_organizations_policy_attachment" "s3_block_public_access" {
  for_each = merge(local.rollout_ous, { management = aws_organizations_organization.this.master_account_id })

  policy_id = aws_organizations_policy.s3_block_public_access.id
  target_id = each.value
}
