# Each repo's ruleset `main`, imported as step 1.1 and the GitHub organization guide
# (Part 8) set it by hand (step 2.4); a change is made here, never in the settings page.
# russetleaf-llm-summarizer had no ruleset `main`; its ruleset is a new resource, without
# an `import` block (merge-gate decision 9, answered A by the operator on 2026-12-30).

locals {
  # The GitHub Actions app: only checks from the repos' own workflows count
  actions_app_id = 15368

  # The summarizer's checks are the check runs GitHub Actions reported on its `main`
  # on 2026-12-30, less `analysis` (OpenSSF Scorecard), which runs on pushes to `main`
  # and on a schedule, never on a pull request, so requiring it would stop every merge
  ruleset_checks = {
    "russetleaf-docs"           = ["build", "checks / bash", "checks / docs", "security / checkov", "security / gitleaks", "security / zizmor", "python-tools"]
    "russetleaf-gitops"         = ["bash / bash", "docs / docs", "manifests", "security / checkov", "security / gitleaks", "security / zizmor"]
    "russetleaf-infra"          = ["bash / bash", "docs / docs", "plan-github", "security / checkov", "security / gitleaks", "security / zizmor", "static"]
    "russetleaf-llm-summarizer" = ["bash / bash", "docs / docs", "python-audit", "python-lint", "python-test", "security / checkov", "security / gitleaks", "security / zizmor"]
    "russetleaf-wordpress"      = ["bash / bash", "docs / docs", "security / checkov", "security / gitleaks", "security / zizmor", "dependency-review"]
  }

  # russetleaf-infra requires a branch to be up to date with main before merging, so
  # the saved plan its apply uses was made from the code that merged (step 2.4 spec,
  # decision 7)
  ruleset_strict = {
    "russetleaf-docs"           = false
    "russetleaf-gitops"         = false
    "russetleaf-infra"          = true
    "russetleaf-llm-summarizer" = false
    "russetleaf-wordpress"      = false
  }

  # The rulesets `main` set by hand, imported
  ruleset_ids = {
    "russetleaf-docs"      = 28369460
    "russetleaf-gitops"    = 28369462
    "russetleaf-infra"     = 28369464
    "russetleaf-wordpress" = 28369465
  }

  # The five repositories with a ruleset `main`
  main_ruleset_repos = toset(concat(keys(local.ruleset_ids), ["russetleaf-llm-summarizer"]))

  # The name the merge gate's check run reports under. russetleaf-docs runs
  # .github/workflows/merge-gate.yml directly on its own pull requests, so its job
  # `merge-gate` reports as `merge-gate`; the other four call it as a reusable workflow
  # from a job `merge-gate`, and GitHub names a called job's check run
  # "<caller job> / <called job>", so theirs reports as `merge-gate / merge-gate`
  merge_gate_context = {
    for repo in local.main_ruleset_repos :
    repo => repo == "russetleaf-docs" ? "merge-gate" : "merge-gate / merge-gate"
  }
}

import {
  for_each = local.ruleset_ids
  to       = github_repository_ruleset.main[each.key]
  id       = "${each.key}:${each.value}"
}

resource "github_repository_ruleset" "main" {
  for_each = local.main_ruleset_repos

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
# operator's sign-in, and the required check `merge-gate` (reported as
# `merge-gate / merge-gate` outside russetleaf-docs; local.merge_gate_context), run on every pull request
# and on edits to its body, fails while the pull request is a production change (ADR
# 1063) and no approving review by the operator covers the last push. A pull request is
# a production change when any changed file, or a rename's old path, matches the
# repository's `.github/merge-gate-paths.txt`, read from the base branch, never from the
# pull request (merge-gate decision 6, answered A on 2026-12-30): in russetleaf-docs
# `.github/`, `renovate/`, `scripts/lib/`, `scripts/templates/`, `scripts/workstation/`,
# `tools/`, `/.claude/settings.json` and `/.claude/agents/` (the last two by merge-gate
# decision 12, answered A on 2026-12-30); in russetleaf-infra and russetleaf-gitops
# every path except `docs/` and Markdown files; in russetleaf-llm-summarizer (merge-gate
# decision 9, answered A on 2026-12-30; its list by decision 14, answer B) every path
# except `docs/` and Markdown files, with `/prompts/`, `/guardrails/` and `/evals/`
# gated again, Markdown included; in russetleaf-wordpress, as built in its
# pull request #48 (merge-gate decision 15, answered A on 2026-12-30), the image
# (`/Dockerfile`, `/.dockerignore`, `/composer.json`, `/composer.lock`, `/config/`,
# `/wp-content/`, `/www/`, `/brand/`), the accepted vulnerabilities and Trivy exceptions
# (`/.vex/`, `/.trivyignore`, `/.trivyignore.yaml`), `/chart/`, `/.github/` and the
# gate's own code (`/tools/check_merge_gate.py`, `/tools/claude_guard_hook.py`), every
# pattern anchored to the root; each list is on its own list. A filled Change section also makes it one: the body can add
# production, never remove it. The App holds no bypass of `main` or `merge-gate` (its
# `exempt` on `main-updates`, decision 5, lifts only that ruleset's update rule), so
# GitHub refuses an agent's merge of a production change the check classifies as one,
# within the spec's known
# gaps: while agents can use the operator's `gh` sign-in they can approve as the
# operator (closed by merge-gate decision 2, answered A, once built); a production
# change in a path a list misses passes on the body's word; and on `pull_request`
# GitHub runs the workflow from the pull request's own merge ref, so a pull request
# that edits the check's workflow or tool can weaken the check that judges it.
#
# The check is required here, in a ruleset of its own, and not in the ruleset `main`.
# The operator cannot approve their own pull request ("Pull request authors cannot
# approve their own pull requests"). Under merge-gate decision 8, answered A by the
# operator on 2026-12-30, this ruleset keeps no bypass actor, and the check's pass for
# the operator's own pull requests is on (`--operator-prs pass`), since the
# `rl-operator` account (merge-gate decision 2, answer A; its name by decision 17,
# answered A on 2026-12-30) and the `agent-branches` ruleset are in force. Without that
# pass every production pull request the operator opens would fail the check, so this
# ruleset exists only while var.merge_gate_operator_path_ready is true (its default);
# set to false, its for_each is empty.
# `main`'s checks, signatures, squash merges
# and its protection from deletion and force pushes keep no bypass either. GitHub
# applies the most restrictive version of a rule across rulesets, so `merge-gate` adds
# to `main`'s required checks.
#
# In the five repositories with a ruleset `main`, russetleaf-llm-summarizer included
# (merge-gate decision 9, answered A by the operator on 2026-12-30: the full ruleset
# `main` and `merge-gate`). New resources without `import` blocks. The check's workflow
# must be on each repository's `main` before this is applied, or every merge there waits
# on a check that never reports.
#
# The App is russetleaf-agent-push (merge-gate decision 3, answered A on 2026-12-30);
# its ID is var.agent_push_app_id. The App is `exempt` on `main-updates` in the four
# public repositories only, not in russetleaf-llm-summarizer, whose pull requests the
# operator merges unless a later decision widens decision 5 (merge-gate decision 5,
# answered A on 2026-12-30), from the same apply that creates this ruleset, never before it. The approver's ID is
# the organization Actions variable MERGE_GATE_APPROVER, set in actions.tf (decision
# 7, answered A on 2026-12-30).

resource "github_repository_ruleset" "merge_gate" {
  # Created because both prerequisites of decision 8 A's pass are in force: the
  # `rl-operator` account (merge-gate decision 2, answer A; its name by decision 17,
  # answered A on 2026-12-30), which moves the operator's
  # `gh` sign-in out of agents' reach, and the `agent-branches` ruleset, which holds the
  # agents' App to `agent/` branches. Without them every production pull request the
  # operator opens would be blocked, so with var.merge_gate_operator_path_ready set to
  # false (the rollback) the set is empty and no merge-gate ruleset exists; the rest of
  # the root plans and applies as before.
  for_each = var.merge_gate_operator_path_ready ? local.main_ruleset_repos : toset([])

  repository  = each.key
  name        = "merge-gate"
  target      = "branch"
  enforcement = "active"

  # No bypass actors (merge-gate decision 8, answered A on 2026-12-30). The check's
  # pass for the operator's own pull requests (authored by the operator's ID, from a
  # branch outside `agent/`) is on (`--operator-prs pass`), since the `rl-operator`
  # account (its name by merge-gate decision 17, answered A on 2026-12-30) and the
  # `agent-branches` ruleset are in force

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
        context        = local.merge_gate_context[each.key]
        integration_id = local.actions_app_id
      }
    }
  }

  # No bypass actor at all (decision 8, answer A), so neither the operator nor the
  # agents' App holds a bypass here (brief 259, option D); checked on every instance
  # whenever the ruleset is created
  lifecycle {
    postcondition {
      condition     = length(self.bypass_actors) == 0
      error_message = "The ruleset merge-gate keeps no bypass actor (merge-gate decision 8, answer A), so the agents' App holds no bypass (brief 259, option D)."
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

  # The repositories russetleaf-renovate is installed on: the four public ones
  renovate_repos = toset(keys(local.ruleset_ids))

  # The repositories the App russetleaf-agent-push is installed on (decision 2, with
  # russetleaf-llm-summarizer added by merge-gate decision 9, answered A on 2026-12-30)
  agent_push_repos = toset(concat(tolist(local.main_ruleset_repos), ["russetleaf-agent-state"]))

  # The repositories where the agents' App is `exempt` on `main-updates`: the four
  # public ones, and no other (merge-gate decision 5, answered A on 2026-12-30).
  # russetleaf-llm-summarizer gets the App (decision 9, answered A) but no exemption,
  # so its pull requests are merged by the operator unless a later decision widens
  # decision 5.
  app_merge_repos = toset(keys(local.ruleset_ids))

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
    for_each = contains(local.renovate_repos, each.key) ? [local.renovate_app_id] : []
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
# and its checks of everyone. In russetleaf-agent-state, where `main` takes direct
# pushes, only the operator and the App update it, both `always` (decision 7, answer A).
#
# Merge-gate decision 5, answered A by the operator on 2026-12-30: the agents' App is
# `exempt` here too, in the four public repositories only, and on no other ruleset, so
# it can merge non-production pull requests there. russetleaf-llm-summarizer, which
# gets the App, the ruleset `main` and the ruleset `merge-gate` by merge-gate decision
# 9 (answered A on 2026-12-30), gets no exemption: its pull requests are merged by the
# operator unless a later decision widens decision 5. Where the App is exempt, the
# ruleset `main` and the ruleset `merge-gate`, which hold no bypass for it (their postconditions check this), still refuse its merge
# of a production change without the operator's approval. That answer rests on the
# ruleset `merge-gate` being in force, so the App's entry exists only once
# var.merge_gate_operator_path_ready creates that ruleset, and `depends_on` applies the
# ruleset first. This changes the intent of the agent push credential spec's decision 3,
# that the App cannot merge a pull request (an Update there).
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

  # In russetleaf-agent-state the agents' App, `always`; in the four public repositories
  # Renovate, `exempt`; in russetleaf-llm-summarizer, where Renovate is not installed,
  # neither
  dynamic "bypass_actors" {
    for_each = each.key == "russetleaf-agent-state" ? [var.agent_push_app_id] : contains(local.renovate_repos, each.key) ? [local.renovate_app_id] : []
    content {
      actor_id    = bypass_actors.value
      actor_type  = "Integration"
      bypass_mode = each.key == "russetleaf-agent-state" ? "always" : "exempt"
    }
  }

  # Merge-gate decision 5, answer A: the agents' App, `exempt`, in the four public
  # repositories only (not russetleaf-llm-summarizer, whose pull requests the operator
  # merges unless a later decision widens decision 5), once the ruleset `merge-gate`
  # exists
  dynamic "bypass_actors" {
    for_each = var.merge_gate_operator_path_ready && contains(local.app_merge_repos, each.key) ? [var.agent_push_app_id] : []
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

  # The ruleset `merge-gate` is applied before the App's exemption (merge-gate decision
  # 5, answer A)
  depends_on = [github_repository_ruleset.merge_gate]

  # The App holds `always` only in russetleaf-agent-state, `exempt` only in the four
  # public repositories while the ruleset `merge-gate` is in force, and nothing in
  # russetleaf-llm-summarizer (merge-gate decision 5, answer A)
  lifecycle {
    postcondition {
      condition = alltrue([
        for actor in self.bypass_actors :
        actor.actor_type != "Integration" || actor.actor_id != var.agent_push_app_id || (
          each.key == "russetleaf-agent-state"
          ? actor.bypass_mode == "always"
          : actor.bypass_mode == "exempt" && var.merge_gate_operator_path_ready && contains(local.app_merge_repos, each.key)
        )
      ])
      error_message = "The agents' App is exempt on main-updates only in the four public repositories, and only while the ruleset merge-gate is in force (merge-gate decision 5, answer A)."
    }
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
