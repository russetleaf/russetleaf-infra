# Each repo's ruleset `main`, imported as step 1.1 and the GitHub organization guide
# (Part 8) set it by hand (step 2.4); a change is made here, never in the settings page.

locals {
  # The GitHub Actions app: only checks from the repos' own workflows count
  actions_app_id = 15368

  ruleset_checks = {
    "russetleaf-docs"      = ["build", "checks / bash", "checks / docs", "security / checkov", "security / gitleaks", "security / zizmor", "python-tools"]
    "russetleaf-gitops"    = ["bash / bash", "docs / docs", "manifests", "security / checkov", "security / gitleaks", "security / zizmor"]
    "russetleaf-infra"     = ["bash / bash", "docs / docs", "plan-github", "security / checkov", "security / gitleaks", "security / zizmor", "static"]
    "russetleaf-wordpress" = ["bash / bash", "docs / docs", "security / checkov", "security / gitleaks", "security / zizmor", "dependency-review"]
  }

  # russetleaf-infra requires a branch to be up to date with main before merging, so
  # the saved plan its apply uses was made from the code that merged (step 2.4 spec,
  # decision 7)
  ruleset_strict = {
    "russetleaf-docs"      = false
    "russetleaf-gitops"    = false
    "russetleaf-infra"     = true
    "russetleaf-wordpress" = false
  }

  ruleset_ids = {
    "russetleaf-docs"      = 28369460
    "russetleaf-gitops"    = 28369462
    "russetleaf-infra"     = 28369464
    "russetleaf-wordpress" = 28369465
  }
}

import {
  for_each = local.ruleset_ids
  to       = github_repository_ruleset.main[each.key]
  id       = "${each.key}:${each.value}"
}

resource "github_repository_ruleset" "main" {
  for_each = local.ruleset_ids

  repository  = each.key
  name        = "main"
  target      = "branch"
  enforcement = "active"

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion            = true
    non_fast_forward    = true
    required_signatures = true

    pull_request {
      required_approving_review_count   = 0
      dismiss_stale_reviews_on_push     = false
      require_code_owner_review         = false
      require_last_push_approval        = false
      required_review_thread_resolution = false
      allowed_merge_methods             = ["squash"]
    }

    required_status_checks {
      strict_required_status_checks_policy = local.ruleset_strict[each.key]
      do_not_enforce_on_create             = false

      dynamic "required_check" {
        for_each = local.ruleset_checks[each.key]
        content {
          context        = required_check.value
          integration_id = local.actions_app_id
        }
      }
    }
  }

  # The merge gate (brief 259, option D): this ruleset keeps no bypass, and the agents'
  # App never gains one
  lifecycle {
    postcondition {
      condition     = length(self.bypass_actors) == 0
      error_message = "The ruleset main keeps no bypass actors (ADR 1063; brief 259, option D)."
    }
  }
}

# The merge gate (russetleaf-docs brief 259, option D, chosen by the operator on
# 2026-12-30): agents open and merge pull requests as a GitHub App, never through the
# operator's sign-in, and the required check `merge-gate`, run on every pull request
# and on edits to its body, fails while the pull request's Change section is filled
# (a production change, ADR 1063) and no approving review by the operator covers the
# last push. The App holds no bypass, so GitHub refuses an agent's merge of a
# production change the check classifies as one, within the spec's known gaps: while
# agents can use the operator's `gh` sign-in they can approve as the operator (PENDING
# merge-gate decision 2); the check reads the Change section the agent writes (PENDING
# merge-gate decision 6); and on `pull_request` GitHub runs the workflow from the pull
# request's own merge ref, so a pull request that edits the check's workflow or tool
# can weaken the check that judges it.
#
# The check is required here, in a ruleset of its own, and not in the ruleset `main`.
# The operator cannot approve their own pull request ("Pull request authors cannot
# approve their own pull requests"). By default (merge-gate decision 8, option A, the
# spec's recommendation, pending), this ruleset keeps no bypass actor, and the check
# itself passes the operator's own pull requests. The alternative, option B behind
# var.merge_gate_operator_bypass, gives the operator a bypass here. GitHub's
# documentation says only that a bypass list lets actors "bypass the rules in the
# ruleset" and does not say a bypass can be limited to one rule; that a bypass covers
# the whole ruleset it is granted in is the agent merge gate spec's inference
# (decision 1), not a GitHub statement. On that reading, a separate ruleset limits a
# bypass under option B to `merge-gate`, and in either option `main`'s checks,
# signatures, squash merges and its protection from deletion and force pushes keep no
# bypass. GitHub applies the most restrictive version of a rule across rulesets, so
# `merge-gate` adds to `main`'s required checks.
#
# In the four repositories with a ruleset `main`. russetleaf-llm-summarizer stays in the
# list but behind var.merge_gate_include_summarizer, false by default, so nothing changes
# there until the operator answers: PENDING merge-gate decision 9: whether the
# summarizer gets the full main ruleset (signatures, no deletion or force push, PR
# required) as well as merge-gate. Its `main` has no other ruleset, so the gate alone
# would be a control and a scope change made without that answer. New resources without
# `import` blocks. The check's workflow must be on each repository's `main` before this
# is applied, or every merge there waits on a check that never reports.
#
# PENDING brief 259 sub-decisions (agent-merge-gate spec): the App's identity and its
# ID (var.merge_gate_agent_app_id, decision 3), the App's merges past `main-updates`
# (var.merge_gate_agent_app_merges, decision 5), the approver's ID
# (var.merge_gate_approver_id, reserved for decision 7), and the bypass design
# (decision 8, below).

locals {
  # PENDING merge-gate decision 9: whether the summarizer gets the full main ruleset
  # (signatures, no deletion or force push, PR required) as well as merge-gate
  merge_gate_repos = toset(concat(
    keys(local.ruleset_ids),
    var.merge_gate_include_summarizer ? ["russetleaf-llm-summarizer"] : []
  ))
}

resource "github_repository_ruleset" "merge_gate" {
  for_each = local.merge_gate_repos

  repository  = each.key
  name        = "merge-gate"
  target      = "branch"
  enforcement = "active"

  # PENDING merge-gate decision 8 (agent-merge-gate spec): written as the spec's
  # recommended option A, under which this ruleset keeps no bypass actor and the check
  # itself passes the operator's own pull requests (authored by the operator's ID, from
  # a branch outside `agent/`). Option B is kept behind var.merge_gate_operator_bypass,
  # false by default: the operator as `OrganizationAdmin` (as `main-updates` names the
  # operator, agent push credential decision 7) in mode `pull_request`, so the operator
  # opens a pull request and chooses the bypass at its merge, which GitHub records in
  # the audit log. The provider's docs (integrations/github 6.13.0, repository_ruleset) list
  # `actor_type` as "Can be one of: `RepositoryRole`, `Team`, `Integration`,
  # `OrganizationAdmin`, `DeployKey`, `EnterpriseOwner`, `User`.", with "If `actor_type`
  # is `User`, `actor_id` is the numeric GitHub user ID.", so `User` (an earlier draft)
  # is valid too; `OrganizationAdmin` takes no `actor_id`
  dynamic "bypass_actors" {
    for_each = var.merge_gate_operator_bypass ? ["OrganizationAdmin"] : []
    content {
      actor_type  = bypass_actors.value
      bypass_mode = "pull_request"
    }
  }

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    required_status_checks {
      strict_required_status_checks_policy = lookup(local.ruleset_strict, each.key, false)
      do_not_enforce_on_create             = false

      required_check {
        context        = "merge-gate"
        integration_id = local.actions_app_id
      }
    }
  }

  # No bypass actor (decision 8, option A), or, only with var.merge_gate_operator_bypass
  # (option B), exactly one, the operator (OrganizationAdmin, mode `pull_request`); in
  # both, no Integration, so the agents' App holds no bypass here (option D)
  lifecycle {
    postcondition {
      condition = (
        length(self.bypass_actors) == (var.merge_gate_operator_bypass ? 1 : 0) &&
        alltrue([for actor in self.bypass_actors :
          actor.actor_type == "OrganizationAdmin" &&
          actor.bypass_mode == "pull_request"
        ]) &&
        length([for actor in self.bypass_actors : actor if actor.actor_type == "Integration"]) == 0 &&
        !contains([for actor in self.bypass_actors : actor.actor_id], var.merge_gate_agent_app_id)
      )
      error_message = "The ruleset merge-gate keeps no bypass actor (merge-gate decision 8, option A, pending), or, with var.merge_gate_operator_bypass (option B), exactly one, the operator (OrganizationAdmin, mode pull_request); and no Integration, so the agents' App holds no bypass (brief 259, option D)."
    }
  }
}

# The agent push credential (russetleaf-docs, the agent push credential spec, decisions 1
# to 3, the operator's answers of 2026-12-29): the GitHub App russetleaf-agent-push, with
# Contents write, may create and update only `agent/` branches (deleting them is left to
# the operator), and in russetleaf-agent-state also push `main` (the step 1.2 spec's
# decision 1, answer A). Four rulesets per repository: `agent-branches`,
# `agent-branch-rules`, `main-updates` and `tags`. New resources without `import` blocks.
# The bypass lists (the spec's decision 7, answer A, and decision 7b, answer B, the
# operator's answers of 2026-12-29) name every actor that makes branches or tags in these repositories, listed from their
# configurations on 2026-12-29: the operator (the organization's owner, `OrganizationAdmin`) and the App
# russetleaf-renovate, which creates and deletes `renovate/` branches and turns on
# auto-merge (installed on the four public repositories only). No workflow pushes a
# branch or a tag, and no repository has a tag or a release.

locals {
  # The App russetleaf-renovate (GET /apps/russetleaf-renovate)
  renovate_app_id = 5997615

  # The repositories the App russetleaf-agent-push is installed on (decision 2)
  agent_push_repos = toset(concat(keys(local.ruleset_ids), ["russetleaf-agent-state"]))

  # fnmatch: `**/*` matches any number of slashes, so `agent/wip/<name>` too
  agent_branch_pattern = "refs/heads/agent/**/*"
}

# Every branch but the agents' and the default branch: only the bypass actors create,
# update or delete one, so the App can create and update `agent/**/*` alone
# (`agent-branch-rules` keeps their deletion to the operator). The default branch is
# excluded for the same purpose as decision 7b on `main-updates` (2026-12-29): with the
# operator's bypass `always`, this ruleset refused a plain pull-request merge into
# `main`. `main` stays protected by the ruleset `main` (pull requests, checks, no
# deletion, no force push) and `main-updates` (no update but a merge); in
# russetleaf-agent-state, by `agent_state_main` and `main-updates`
resource "github_repository_ruleset" "agent_branches" {
  for_each = local.agent_push_repos

  repository  = each.key
  name        = "agent-branches"
  target      = "branch"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  dynamic "bypass_actors" {
    for_each = each.key == "russetleaf-agent-state" ? [] : [local.renovate_app_id]
    content {
      actor_id    = bypass_actors.value
      actor_type  = "Integration"
      bypass_mode = "always"
    }
  }

  conditions {
    ref_name {
      include = ["~ALL"]
      exclude = [local.agent_branch_pattern, "~DEFAULT_BRANCH"]
    }
  }

  rules {
    creation = true
    update   = true
    deletion = true
  }
}

# The agents' branches: signed commits, no force pushes, no deletion; the operator
# bypasses, to delete a merged branch
resource "github_repository_ruleset" "agent_branch_rules" {
  for_each = local.agent_push_repos

  repository  = each.key
  name        = "agent-branch-rules"
  target      = "branch"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  conditions {
    ref_name {
      include = [local.agent_branch_pattern]
      exclude = []
    }
  }

  rules {
    deletion            = true
    non_fast_forward    = true
    required_signatures = true
  }
}

# `main` is updated only by a pull request's merge, by the operator or Renovate's
# auto-merge, so the App cannot merge a pull request with Contents write. The operator
# and Renovate are `exempt` (the spec's decision 7b, answer B, 2026-12-29): the rule is
# not run for them, so a plain merge (`gh pr merge --squash`, Renovate's auto-merge)
# passes, where the mode `pull_request` refused every merge that did not choose the
# bypass. An exempt update leaves no bypass audit entry; the merge is still recorded as
# the pull request's, and the separate ruleset `main` still requires a pull request
# and its checks of everyone. The App is on no list here, so it still cannot update
# `main`. In russetleaf-agent-state, where `main` takes direct pushes, only the
# operator and the App update it, both `always` (decision 7, answer A).
#
# PENDING merge-gate decision 5 (agent-merge-gate spec; its recommended option A): the
# agents' App `exempt` here, in the four repositories with a ruleset `main` only, so it
# can merge non-production pull requests, while the ruleset `main` and the required
# check `merge-gate`, which hold no bypass for it, still refuse its merge of a
# production change. Off until the operator answers: var.merge_gate_agent_app_merges is
# false by default.
resource "github_repository_ruleset" "main_updates" {
  for_each = local.agent_push_repos

  repository  = each.key
  name        = "main-updates"
  target      = "branch"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = each.key == "russetleaf-agent-state" ? "always" : "exempt"
  }

  bypass_actors {
    actor_id    = each.key == "russetleaf-agent-state" ? var.agent_push_app_id : local.renovate_app_id
    actor_type  = "Integration"
    bypass_mode = each.key == "russetleaf-agent-state" ? "always" : "exempt"
  }

  # PENDING merge-gate decision 5: the agents' App, `exempt`, outside
  # russetleaf-agent-state, only once var.merge_gate_agent_app_merges is set
  dynamic "bypass_actors" {
    for_each = var.merge_gate_agent_app_merges && each.key != "russetleaf-agent-state" ? [var.merge_gate_agent_app_id] : []
    content {
      actor_id    = bypass_actors.value
      actor_type  = "Integration"
      bypass_mode = "exempt"
    }
  }

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    update = true
  }
}

# Tags: only the operator creates, moves or deletes one, so the App cannot make a tag, or
# a release with a new tag
resource "github_repository_ruleset" "tags" {
  for_each = local.agent_push_repos

  repository  = each.key
  name        = "tags"
  target      = "tag"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  conditions {
    ref_name {
      include = ["~ALL"]
      exclude = []
    }
  }

  rules {
    creation = true
    update   = true
    deletion = true
  }
}

# russetleaf-agent-state: the private repository holding the coding agent's resume file
# (session state, never secrets), so it survives a workstation failure (decision log,
# 2026-12-28). `main` takes direct pushes, protected by these two rulesets, with the
# operator as the only bypass actor (the step 1.2 spec's decision 1, answer A, 2026-12-29).
# Rulesets on a private repository need the GitHub Team plan, which the organization has
# had since 2026-12-28. Drafted in pull request #105.
resource "github_repository_ruleset" "agent_state_main" {
  repository  = "russetleaf-agent-state"
  name        = "main"
  target      = "branch"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion            = true
    non_fast_forward    = true
    required_signatures = true
  }
}

# No workflow files, so nothing in the repository ever runs on GitHub Actions
resource "github_repository_ruleset" "agent_state_workflow_files" {
  repository  = "russetleaf-agent-state"
  name        = "workflow-files"
  target      = "push"
  enforcement = "active"

  bypass_actors {
    actor_type  = "OrganizationAdmin"
    bypass_mode = "always"
  }

  rules {
    file_path_restriction {
      restricted_file_paths = [".github/workflows/**"]
    }
  }
}
