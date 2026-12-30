# The organization's GitHub Actions policy (GitHub organization guide, Part 9): only
# the organization's own actions, GitHub's, and an allow-list of others, each for all
# its versions so Renovate's new pinned commits match; the default workflow token
# read-only and unable to create or approve pull requests. A new outside action is
# added here in the change that first uses it.

locals {
  # The operator's GitHub user ID, public on GitHub's API, the apply and plan
  # environments' required reviewer
  operator_github_id = 64995077

  allowed_actions = [
    "DavidAnson/markdownlint-cli2-action@*",
    # The kind cluster rl-ci for russetleaf-wordpress's ci-kind (step 5.4)
    "helm/kind-action@*",
    "jdx/mise-action@*",
    "kujov/gitlab-sync@*",
    "ossf/scorecard-action@*",
    "renovatebot/github-action@*",
  ]
}

import {
  to = github_actions_organization_permissions.this
  id = "russetleaf"
}

resource "github_actions_organization_permissions" "this" {
  allowed_actions      = "selected"
  enabled_repositories = "all"

  allowed_actions_config {
    github_owned_allowed = true
    verified_allowed     = false
    patterns_allowed     = local.allowed_actions
  }
}

import {
  to = github_actions_organization_workflow_permissions.this
  id = "russetleaf"
}

resource "github_actions_organization_workflow_permissions" "this" {
  organization_slug                = "russetleaf"
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}
