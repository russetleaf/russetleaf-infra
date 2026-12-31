# The GitHub OIDC provider and CI roles in every member account CI reaches (Phase 1
# step 2.1 spec): the OIDC provider and the audit role in each, nothing in the
# management account (decision 2). Plan and apply roles only where a workflow uses
# them: russetleaf-shared-services, for envs/github (step 2.4 spec, decision 1).
# russetleaf-onprem, Security Tooling and Log Archive had them from step 2.1, unused,
# and they were removed (project review 2026-12-27), since every same-repo pull
# request could assume such a plan role and decrypt its account's state. They
# return, with their entry in state_keys below, in the change that gives a workflow
# their root module: improvement I1-29 for envs/security (Security Tooling and Log
# Archive); none is planned for envs/onprem.
#
# russetleaf-aws holds two root modules, envs/aws-edge and envs/aws (ADR 3006), so its
# roles are per environment (Phase 3 step 1.1 spec): rl-aws-github-demo-apply now,
# used by the demo-up and demo-down workflows from step 1.3 (decisions 1: B and 2: C);
# the edge's roles and the demo plan role come with the workflows that use them.

locals {
  # The GitHub organization's and russetleaf-infra's IDs, and the repository's OIDC
  # subject prefix, from gh api repos/russetleaf/russetleaf-infra/actions/oidc/customization/sub
  # (use_immutable_subject: true; read 2026-12-20). The organization's ID is the one
  # in envs/org's identity perimeter RCP.
  github_org_id  = "356014208"
  github_repo_id = "1477102231"
  sub_prefix     = "repo:russetleaf@${local.github_org_id}/russetleaf-infra@${local.github_repo_id}"

  # The state keys of each account with plan and apply roles; every policy that
  # grants state or the passphrase is built from this map. An account added back
  # (I1-29) gets its keys here and plan_and_apply = true in its module: envs/security
  # is one root module across Security Tooling and Log Archive (step 2.1b), so both
  # would get ["envs/security/terraform.tfstate"].
  state_keys = {
    shared = ["envs/shared/terraform.tfstate", "envs/github/terraform.tfstate"]
  }

  # The per-environment roles' state, by <account code>-<environment>-<kind>: the keys
  # each reads and writes (with their locks), and the keys it only reads. The demo
  # stack reads the edge's outputs through terraform_remote_state (Phase 3 plan step
  # 1.2); no edge role reads the demo state.
  env_state_roles = {
    "aws-demo-apply" = {
      account     = "aws"
      environment = "demo"
      role        = "rl-aws-github-demo-apply"
      write_keys  = ["envs/aws/terraform.tfstate"]
      read_keys   = ["envs/aws-edge/terraform.tfstate"]
    }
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
  plan_and_apply         = false # no workflow uses them (top of this file)
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_security" {
  source    = "./modules/github-roles"
  providers = { aws = aws.security }

  account_code           = "security"
  plan_and_apply         = false # until I1-29 (top of this file)
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

module "roles_logs" {
  source    = "./modules/github-roles"
  providers = { aws = aws.logs }

  account_code           = "logs"
  plan_and_apply         = false # until I1-29 (top of this file)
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

module "roles_aws" {
  source    = "./modules/github-roles"
  providers = { aws = aws.aws }

  account_code   = "aws"
  plan_and_apply = false # per environment instead (top of this file)
  environments = {
    # envs/aws is applied only by the demo workflows (ADR 3006; plan step 1.9)
    # The trust subject is var.demo_apply_subject: pending the step 1.1 spec's
    # decision 3 (which runners the demo workflows use). How the role gets the
    # permissions of steps 1.3 to 1.7, beyond its state access, the Stack guard and
    # the snapshot-prune grant: PENDING the operator, the same spec's decision 5
    # (recommendation C, one policy per step); no step's allows are granted here
    demo = { apply_workflows = ["demo-up", "demo-down"], subject = var.demo_apply_subject }
  }
  sub_prefix             = local.role_inputs.sub_prefix
  github_org_id          = local.role_inputs.github_org_id
  github_repo_id         = local.role_inputs.github_repo_id
  prowler_additions_json = local.role_inputs.prowler_additions_json
}

locals {
  # The plan and apply roles, which read state and the passphrase. Their ARNs are
  # built from the account IDs, so the policies that name them are known at plan
  # time and checked with Access Analyzer before the apply; each such policy
  # depends on the role modules, since KMS and S3 refuse a principal that does not
  # exist yet. The modules take nothing from this module's resources, so no cycle.
  state_roles = merge(
    merge([for code in keys(local.state_keys) : {
      for kind in ["plan", "apply"] : "${code}-${kind}" => {
        arn        = "arn:aws:iam::${var.account_ids[code]}:role/rl-${code}-github-${kind}"
        write_keys = local.state_keys[code]
        read_keys  = []
      }
    }]...),
    { for name, r in local.env_state_roles : name => {
      arn        = "arn:aws:iam::${var.account_ids[r.account]}:role/${r.role}"
      write_keys = r.write_keys
      read_keys  = r.read_keys
    } },
  )
  state_role_list = [for r in values(local.state_roles) : r.arn]
}
