variable "account_code" {
  description = "The account's code in role names (naming standard): shared, onprem, security, logs, backup, policytest or aws."
  type        = string
}

variable "plan_and_apply" {
  description = "Whether the account gets the plan and apply roles as well as the audit role."
  type        = bool
}

variable "environments" {
  description = "Per-environment apply roles, rl-<account code>-github-<environment>-apply, for an account that holds more than one root module (Phase 3 step 1.1 spec): by short environment name, the workflows (the OIDC workflow claim, each workflow's name) that may assume the role, on main. The trust subject is the module's repository's apply environment unless subject names another repository of the same organization (its subject prefix, its repository ID and its GitHub environment): an input because the step 1.1 spec's decision 3 (which runners the demo workflows use) is pending, and its option A moves the workflows to a private repository."
  type = map(object({
    apply_workflows = list(string)
    subject = optional(object({
      sub_prefix    = string
      repository_id = string
      environment   = optional(string, "apply")
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for name, env in var.environments : can(regex("^[a-z]+$", name)) && length(env.apply_workflows) > 0])
    error_message = "Each environment has a short lower-case name (letters only) and names at least one workflow."
  }

  # A literal subject in GitHub's immutable format, never a pattern
  validation {
    condition = alltrue([for env in var.environments : env.subject == null ? true : (
      can(regex("^repo:[A-Za-z0-9-]+@[0-9]+/[A-Za-z0-9._-]+@[0-9]+$", env.subject.sub_prefix)) &&
      can(regex("^[0-9]+$", env.subject.repository_id)) &&
      endswith(env.subject.sub_prefix, "@${env.subject.repository_id}") &&
      can(regex("^[A-Za-z0-9._-]+$", env.subject.environment))
    )])
    error_message = "A subject is repo:<owner>@<owner ID>/<repo>@<repo ID>, ending in its repository_id, and a GitHub environment's name, with no wildcard."
  }
}

variable "sub_prefix" {
  description = "The repository's OIDC subject prefix, repo:<owner>@<owner ID>/<repo>@<repo ID>."
  type        = string
}

variable "github_org_id" {
  description = "The GitHub organization's ID (the repository_owner_id claim)."
  type        = string
}

variable "github_repo_id" {
  description = "russetleaf-infra's repository ID (the repository_id claim)."
  type        = string
}

variable "prowler_additions_json" {
  description = "The Prowler additions policy document."
  type        = string
}
