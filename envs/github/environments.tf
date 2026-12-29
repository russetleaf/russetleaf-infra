# Each repo's environments (step 2.4): `apply` (OpenTofu's applies, with the operator as
# required reviewer), `gitlab-sync` (the mirror), and in russetleaf-docs `github-pages`,
# `renovate` and `slack-security`; each deploys only from `main`. In russetleaf-infra
# also `plan` (below), from any branch. Their secrets are set by hand (the setup
# guides) and are not managed here.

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
  }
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

# Environments created here rather than imported (step 5.5), so they are a map of their
# own: the map above imports every entry by ID. Each deploys only from `main`, with no
# required reviewer, and their secrets and variables are set by hand (the GitHub
# organization guide), like the others'. The private repository's environment
# (russetleaf-onprem-jobs/gitlab-sync) is added by a later change, applied only after
# the organization is on the GitHub Team plan and the repository exists:
#   - russetleaf-gitops/dispatch: the dispatch App russetleaf-dispatch's key (secret
#     DISPATCH_APP_PRIVATE_KEY) and Client ID (variable DISPATCH_APP_CLIENT_ID), with which
#     workflows on main start jobs in russetleaf-onprem-jobs. Only workflows triggered by
#     workflow_dispatch, schedule or push to main may use it (the shared trigger check,
#     decision 3A). russetleaf-infra gets its own when its on-premises applies move to
#     the runners;
#   - russetleaf-gitops/promotion: the promotion App russetleaf-promotion's second key
#     (secret PROMOTION_APP_PRIVATE_KEY) and its Client ID (variable
#     PROMOTION_APP_CLIENT_ID), with which the promotion pipeline's job promote-to-prod
#     opens production's pull requests (step 5.7, decision 3A), on a GitHub-hosted
#     runner; the first key is in russetleaf-wordpress's release environment (step 5.3),
#     so each key can be revoked on its own.
#
# Step 5.3's prep branch (prep-5.3-image-promotion, da11068) adds russetleaf-wordpress's
# release environment the other way: an entry in local.environments with
# policy_id = null, with the import blocks filtered through local.environments_imported.
# Both must not merge as they are, or one environment pattern is half-applied; the branch
# that merges second moves release into new_environments below (one place for every
# environment created here), and drops environments_imported (the promotion pipeline
# guide, "Part 5: The order of the changes").
locals {
  new_environments = {
    "russetleaf-gitops/dispatch"  = { repository = "russetleaf-gitops", environment = "dispatch" }
    "russetleaf-gitops/promotion" = { repository = "russetleaf-gitops", environment = "promotion" }
  }
}

resource "github_repository_environment" "new" {
  for_each = local.new_environments

  repository          = each.value.repository
  environment         = each.value.environment
  can_admins_bypass   = true
  prevent_self_review = false

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "new" {
  for_each = local.new_environments

  repository     = each.value.repository
  environment    = github_repository_environment.new[each.key].environment
  branch_pattern = "main"
}
