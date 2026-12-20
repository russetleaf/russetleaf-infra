# The policy rollout beyond Policy Staging (Phase 1 step 2.0 spec, "Policy
# rollout"). Every policy is already attached to Policy Staging and tested in the
# policy test account (the AWS Organization policy tests setup guide). AWS's guide
# "Organizing Your AWS Environment Using Multiple Accounts" (Policy Staging OU):
# "Once you have tested changes in the Policy Staging OU, we recommend that you
# temporarily associate the policy changes to a single account in the intended OU.
# If the changes are ultimately targeting an OU, apply the changes to the intended
# OU and remove the changes from the account only after you have validated that the
# changes are working as intended." So the first stage attached each policy to one
# account in each real OU, and the management policies also to the management
# account, which SCPs and RCPs never affect but they do. The second stage attaches
# the SCPs and RCPs to the OUs and the management policies to the root, which also
# covers the management account (decision log, 2026-12-20); the account
# attachments stay until the OU attachments are tested, and the last stage removes
# them.

locals {
  # One account in each real OU: Infrastructure, Security and Workloads
  rollout_accounts = {
    "russetleaf-backup"      = aws_organizations_account.this["russetleaf-backup"].id
    "russetleaf-log-archive" = aws_organizations_account.this["russetleaf-log-archive"].id
    "russetleaf-onprem"      = aws_organizations_account.this["russetleaf-onprem"].id
  }

  # The management policies (policies.tf) apply to the management account too
  rollout_management_accounts = merge(local.rollout_accounts, {
    "russetleaf-management" = var.management_account_id
  })

  # The second stage: the SCPs and RCPs on the real OUs, the management policies on
  # the root, which covers the management account and every OU
  rollout_ous = {
    infrastructure = aws_organizations_organizational_unit.this["infrastructure"].id
    security       = aws_organizations_organizational_unit.this["security"].id
    workloads      = aws_organizations_organizational_unit.this["workloads"].id
  }

  rollout_ou_scps = {
    for pair in setproduct(keys(local.policy_staging_scps), keys(local.rollout_ous)) :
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

  rollout_scps = {
    for pair in setproduct(keys(local.policy_staging_scps), keys(local.rollout_accounts)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = local.policy_staging_scps[pair[0]]
      target_id = local.rollout_accounts[pair[1]]
    }
  }

  rollout_rcps = {
    for pair in setproduct(keys(local.resource_control_policies), keys(local.rollout_accounts)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = aws_organizations_policy.rcp[pair[0]].id
      target_id = local.rollout_accounts[pair[1]]
    }
  }

  rollout_management_policies = {
    for pair in setproduct(keys(local.management_policies), keys(local.rollout_management_accounts)) :
    "${pair[0]}/${pair[1]}" => {
      policy_id = aws_organizations_policy.management[pair[0]].id
      target_id = local.rollout_management_accounts[pair[1]]
    }
  }
}

resource "aws_organizations_policy_attachment" "scp_rollout" {
  for_each = local.rollout_scps

  policy_id = each.value.policy_id
  target_id = each.value.target_id
}

resource "aws_organizations_policy_attachment" "rcp_rollout" {
  for_each = local.rollout_rcps

  policy_id = each.value.policy_id
  target_id = each.value.target_id
}

resource "aws_organizations_policy_attachment" "management_policy_rollout" {
  for_each = local.rollout_management_policies

  policy_id = each.value.policy_id
  target_id = each.value.target_id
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
