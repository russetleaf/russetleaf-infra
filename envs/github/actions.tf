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

# The merge gate's approver (russetleaf-docs, the agent merge gate spec, decision 7,
# answered A by the operator on 2026-12-30): the `merge-gate` check accepts a
# production change only with an approving review by this numeric user ID that covers
# the head commit. The same ID as the environments' required reviewer, never a second
# copy; only an organization owner can change an organization variable. Not a secret.
# A new resource without an `import` block.
# The resource needs the organization permission Variables on this root's GitHub Apps
# (the agent merge gate's decision 13, answered A by the operator on 2026-12-30):
# read-only on russetleaf-opentofu-read for plans, read and write on russetleaf-opentofu
# for applies, granted by the agent merge gate setup guide before this is applied.
resource "github_actions_organization_variable" "merge_gate_approver" {
  variable_name = "MERGE_GATE_APPROVER"
  visibility    = "all"
  value         = tostring(local.operator_github_id)
}
