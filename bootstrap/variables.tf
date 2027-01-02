variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054), and is written once into the passphrase secret: the Bitwarden item \"OpenTofu russetleaf - state passphrase\", passed as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "account_ids" {
  description = "The member accounts' IDs by account code (shared, onprem, security, logs, backup, policytest, aws); kept out of Git, in bootstrap.tfvars."
  type        = map(string)

  validation {
    condition = alltrue([for code in ["shared", "onprem", "security", "logs", "backup", "policytest", "aws"] :
    can(regex("^[0-9]{12}$", lookup(var.account_ids, code, "")))])
    error_message = "account_ids needs a 12-digit ID for each of shared, onprem, security, logs, backup, policytest and aws."
  }
}

variable "demo_apply_subject" {
  description = "Pending the Phase 3 step 1.1 spec's decision 3 (which runners the demo workflows use): the repository whose jobs may assume rl-aws-github-demo-apply, as its OIDC subject prefix (repo:<owner>@<owner ID>/<repo>@<repo ID>), its repository ID and its GitHub environment. Null, the default, keeps russetleaf-infra's apply environment, as built (options B and C); option A sets the private repository's. Repository IDs are not secrets. The role's permissions for steps 1.3 to 1.7 are PENDING the same spec's decision 5 (recommendation C, one policy per step)."
  type = object({
    sub_prefix    = string
    repository_id = string
    environment   = optional(string, "apply")
  })
  default = null
}
