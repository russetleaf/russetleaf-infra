variable "account_code" {
  description = "The account's code in role names (naming standard): shared, onprem, security, logs, backup, policytest or aws."
  type        = string
}

variable "plan_and_apply" {
  description = "Whether the account gets the plan and apply roles as well as the audit role."
  type        = bool
}

variable "environments" {
  description = "Per-environment apply roles, rl-<account code>-github-<environment>-apply, for an account that holds more than one root module (Phase 3 step 1.1 spec): by short environment name, the workflows (the OIDC workflow claim, each workflow's name) that may assume the role, in the apply environment on main."
  type = map(object({
    apply_workflows = list(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for name, env in var.environments : can(regex("^[a-z]+$", name)) && length(env.apply_workflows) > 0])
    error_message = "Each environment has a short lower-case name (letters only) and names at least one workflow."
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
