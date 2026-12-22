variable "account_code" {
  description = "The account's code in role names (naming standard): shared, onprem, security, logs, backup or policytest."
  type        = string
}

variable "plan_and_apply" {
  description = "Whether the account gets the plan and apply roles as well as the audit role."
  type        = bool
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
