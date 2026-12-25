# Each repo's environments (step 2.4): `apply` (OpenTofu's applies, with the operator as
# required reviewer), `gitlab-sync` (the mirror), and in russetleaf-docs `github-pages`,
# `renovate` and `slack-security`; each deploys only from `main`. Their secrets are set
# by hand (the setup guides) and are not managed here.

locals {
  stale_test_wait = ["russetleaf-gitops/gitlab-sync", "russetleaf-wordpress/gitlab-sync"]

  environments = {
    "russetleaf-docs/github-pages"     = { repository = "russetleaf-docs", environment = "github-pages", policy_id = 65262351, reviewers = false, admins_bypass = true }
    "russetleaf-docs/gitlab-sync"      = { repository = "russetleaf-docs", environment = "gitlab-sync", policy_id = 68895066, reviewers = false, admins_bypass = true }
    "russetleaf-docs/renovate"         = { repository = "russetleaf-docs", environment = "renovate", policy_id = 68919169, reviewers = false, admins_bypass = true }
    "russetleaf-docs/slack-security"   = { repository = "russetleaf-docs", environment = "slack-security", policy_id = 69290981, reviewers = false, admins_bypass = true }
    "russetleaf-gitops/gitlab-sync"    = { repository = "russetleaf-gitops", environment = "gitlab-sync", policy_id = 68895070, reviewers = false, admins_bypass = true }
    "russetleaf-infra/apply"           = { repository = "russetleaf-infra", environment = "apply", policy_id = 71883741, reviewers = true, admins_bypass = true }
    "russetleaf-infra/gitlab-sync"     = { repository = "russetleaf-infra", environment = "gitlab-sync", policy_id = 68895073, reviewers = false, admins_bypass = true }
    "russetleaf-wordpress/gitlab-sync" = { repository = "russetleaf-wordpress", environment = "gitlab-sync", policy_id = 68895077, reviewers = false, admins_bypass = true }
  }
}

import {
  for_each = local.environments
  to       = github_repository_environment.this[each.key]
  id       = "${each.value.repository}:${each.value.environment}"
}

import {
  for_each = local.environments
  to       = github_repository_environment_deployment_policy.main[each.key]
  id       = "${each.value.repository}:${each.value.environment}:${each.value.policy_id}"
}

resource "github_repository_environment" "this" {
  for_each = local.environments

  repository          = each.value.repository
  environment         = each.value.environment
  can_admins_bypass   = each.value.admins_bypass
  prevent_self_review = false
  # Step 2.4's stale-plan test, removed after it
  wait_timer = contains(local.stale_test_wait, each.key) ? 1 : null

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
