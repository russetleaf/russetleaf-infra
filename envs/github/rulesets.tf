# Each repo's ruleset `main`, imported as step 1.1 and the GitHub organization guide
# (Part 8) set it by hand (step 2.4); a change is made here, never in the settings page.

locals {
  # The GitHub Actions app: only checks from the repos' own workflows count
  actions_app_id = 15368

  ruleset_checks = {
    "russetleaf-docs"      = ["build", "checks / bash", "checks / docs", "security / checkov", "security / gitleaks", "security / zizmor", "python-tools"]
    "russetleaf-gitops"    = ["bash / bash", "docs / docs", "security / checkov", "security / gitleaks", "security / zizmor"]
    "russetleaf-infra"     = ["bash / bash", "docs / docs", "security / checkov", "security / gitleaks", "security / zizmor"]
    "russetleaf-wordpress" = ["bash / bash", "docs / docs", "security / checkov", "security / gitleaks", "security / zizmor", "dependency-review"]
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
      strict_required_status_checks_policy = false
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
