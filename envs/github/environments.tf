# Each repo's environments (step 2.4): `apply` (OpenTofu's applies, with the operator as
# required reviewer), `gitlab-sync` (the mirror), in russetleaf-docs `github-pages`,
# `renovate` and `slack-security`, and in russetleaf-wordpress `release` (the
# russetleaf-promotion App's key, step 5.3); each deploys only from `main`. In
# russetleaf-infra also `plan` (below), from any branch. Their secrets and variables are
# set by hand (the setup guides) and are not managed here.
#
# An entry with a policy_id was made by hand before step 2.4 and is imported; an entry
# created here has policy_id = null, and no import block.

locals {
  environments = {
    "russetleaf-docs/github-pages"     = { repository = "russetleaf-docs", environment = "github-pages", policy_id = 65262351, reviewers = false, admins_bypass = true }
    "russetleaf-docs/gitlab-sync"      = { repository = "russetleaf-docs", environment = "gitlab-sync", policy_id = 68895066, reviewers = false, admins_bypass = true }
    "russetleaf-docs/renovate"         = { repository = "russetleaf-docs", environment = "renovate", policy_id = 68919169, reviewers = false, admins_bypass = true }
    "russetleaf-docs/slack-security"   = { repository = "russetleaf-docs", environment = "slack-security", policy_id = 69290981, reviewers = false, admins_bypass = true }
    "russetleaf-gitops/gitlab-sync"    = { repository = "russetleaf-gitops", environment = "gitlab-sync", policy_id = 68895070, reviewers = false, admins_bypass = true }
    "russetleaf-infra/apply"           = { repository = "russetleaf-infra", environment = "apply", policy_id = 71883741, reviewers = true, admins_bypass = true }
    "russetleaf-infra/gitlab-sync"     = { repository = "russetleaf-infra", environment = "gitlab-sync", policy_id = 68895073, reviewers = false, admins_bypass = true }
    "russetleaf-wordpress/gitlab-sync" = { repository = "russetleaf-wordpress", environment = "gitlab-sync", policy_id = 68895077, reviewers = false, admins_bypass = true }
    "russetleaf-wordpress/release"     = { repository = "russetleaf-wordpress", environment = "release", policy_id = null, reviewers = false, admins_bypass = true }
  }

  environments_imported = { for key, env in local.environments : key => env if env.policy_id != null }
}

# russetleaf-infra's `plan` environment: the pull requests' plan job (opentofu-pr) runs
# in it, and only its jobs can assume the plan role in russetleaf-shared-services
# (bootstrap/modules/github-roles), which reads the state passphrase. The operator
# approves each run (project review 2026-12-27, finding 2a), after reading the pull
# request's changes, since a plan runs the pull request's code; self-review is allowed,
# as the operator approves the plans of their own pull requests. No deployment branch
# rule: pull requests' branches must deploy to it.
resource "github_repository_environment" "plan" {
  repository          = "russetleaf-infra"
  environment         = "plan"
  can_admins_bypass   = true
  prevent_self_review = false

  reviewers {
    users = [local.operator_github_id]
  }
}

import {
  for_each = local.environments_imported
  to       = github_repository_environment.this[each.key]
  id       = "${each.value.repository}:${each.value.environment}"
}

import {
  for_each = local.environments_imported
  to       = github_repository_environment_deployment_policy.main[each.key]
  id       = "${each.value.repository}:${each.value.environment}:${each.value.policy_id}"
}

resource "github_repository_environment" "this" {
  for_each = local.environments

  repository          = each.value.repository
  environment         = each.value.environment
  can_admins_bypass   = each.value.admins_bypass
  prevent_self_review = false

  dynamic "reviewers" {
    for_each = each.value.reviewers ? [1] : []
    content {
      users = [local.operator_github_id]
    }
  }

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "main" {
  for_each = local.environments

  repository     = each.value.repository
  environment    = github_repository_environment.this[each.key].environment
  branch_pattern = "main"
}
