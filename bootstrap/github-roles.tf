# The GitHub OIDC provider and CI roles in every member account CI reaches (Phase 1
# step 2.1 spec): plan, apply and audit in the four accounts CI deploys to, the
# audit role alone in russetleaf-backup and russetleaf-policy-test, nothing in the
# management account (decision 2).

locals {
  # The GitHub organization's and russetleaf-infra's IDs, and the repository's OIDC
  # subject prefix, from gh api repos/russetleaf/russetleaf-infra/actions/oidc/customization/sub
  # (use_immutable_subject: true; read 2026-12-20). The organization's ID is the one
  # in envs/org's identity perimeter RCP.
  github_org_id  = "356014208"
  github_repo_id = "1477102231"
  sub_prefix     = "repo:russetleaf@${local.github_org_id}/russetleaf-infra@${local.github_repo_id}"

  # Each account's state keys, for its plan and apply roles. envs/security is one
  # root module across Security Tooling and Log Archive (step 2.1b).
  state_keys = {
    shared   = ["envs/shared/terraform.tfstate"]
    onprem   = ["envs/onprem/terraform.tfstate"]
    security = ["envs/security/terraform.tfstate"]
    logs     = ["envs/security/terraform.tfstate"]
  }

  # Prowler's prowler-additions-policy.json at prowler-cloud/prowler commit
  # ca143bbf3a6f01f0298d15d56c83663df9fee176, without securityhub:BatchImportFindings,
  # a write action (step 7.5 sends no findings to Security Hub; decision log 2026-12-20)
  prowler_additions_json = file("${path.module}/policies/prowler-additions.json")

  role_inputs = {
    sub_prefix             = local.sub_prefix
    github_org_id          = local.github_org_id
    github_repo_id         = local.github_repo_id
    prowler_additions_json = local.prowler_additions_json
  }
}

module "roles_shared" {
  source    = "./modules/github-roles"
  providers = { aws = aws.shared }

  account_code           = "shared"
  plan_and_apply         = true
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_onprem" {
  source    = "./modules/github-roles"
  providers = { aws = aws.onprem }

  account_code           = "onprem"
  plan_and_apply         = true
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_security" {
  source    = "./modules/github-roles"
  providers = { aws = aws.security }

  account_code           = "security"
  plan_and_apply         = true
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_logs" {
  source    = "./modules/github-roles"
  providers = { aws = aws.logs }

  account_code           = "logs"
  plan_and_apply         = true
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_backup" {
  source    = "./modules/github-roles"
  providers = { aws = aws.backup }

  account_code           = "backup"
  plan_and_apply         = false
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_policytest" {
  source    = "./modules/github-roles"
  providers = { aws = aws.policytest }

  account_code           = "policytest"
  plan_and_apply         = false
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

locals {
  # The plan and apply roles, which read state and the passphrase. Their ARNs come
  # from the modules' outputs, so each policy that names a role waits for that role
  # (KMS and S3 refuse a principal that does not exist yet) without waiting for the
  # role's own policy, which names the key.
  role_outputs = {
    shared   = module.roles_shared
    onprem   = module.roles_onprem
    security = module.roles_security
    logs     = module.roles_logs
  }
  state_roles = merge([for code in keys(local.state_keys) : {
    "${code}-plan"  = { code = code, arn = local.role_outputs[code].plan_role_arn }
    "${code}-apply" = { code = code, arn = local.role_outputs[code].apply_role_arn }
  }]...)
  state_role_list = [for r in values(local.state_roles) : r.arn]
}
