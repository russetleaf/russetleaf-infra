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
}

# russetleaf-agent-state: the private repository holding the coding agent's resume file
# (session state, never secrets), so it survives a workstation failure (decision log,
# 2026-12-28). New resources without `import` blocks: the repository is created by hand
# (`envs/github` does not create repositories) before this applies, and rulesets on a
# private repository need the GitHub Team plan (step 5.5). `main` keeps signed commits
# and forbids force pushes and deletion; whether the agent pushes to it directly, with no
# pull request, is pending the operator (the brief in russetleaf-docs, decision log of
# 2026-12-28); this ruleset is written for the recommended option.
resource "github_repository_ruleset" "agent_state_main" {
  repository  = "russetleaf-agent-state"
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
  }
}

# No workflow files, so nothing in the repository ever runs on GitHub Actions; the
# operator is the only bypass actor, as for russetleaf-onprem-jobs.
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
