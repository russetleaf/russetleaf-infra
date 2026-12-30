variable "state_passphrase" {
  description = "The passphrase for the state and plan encryption, read by CI from Secrets Manager (rl/org/opentofu/state-passphrase)."
  type        = string
  sensitive   = true
}

variable "github_app" {
  description = "The GitHub App OpenTofu signs in as: the JSON of rl/org/github/opentofu-read-app (plans) or rl/org/github/opentofu-app (applies), read by CI from Secrets Manager."
  type = object({
    app_id          = string
    installation_id = string
    private_key     = string
  })
  sensitive = true
  # Ephemeral: kept out of the saved plan and the state, so the apply can sign in as the
  # write app with the plan made by the read app; a saved plan otherwise refuses a
  # different value ("Mismatch between input and plan variable value", 2026-12-25)
  ephemeral = true
}

variable "agent_push_app_id" {
  description = "The App ID of the GitHub App russetleaf-agent-push (the agent push credential spec in russetleaf-docs, decision 1), shown under App ID on the App's settings page once the operator creates it; not a secret. CI sets it from the repository's Actions variable AGENT_PUSH_APP_ID. No default: no plan of envs/github runs until the App exists and the variable is set."
  type        = number
  nullable    = false

  validation {
    condition     = var.agent_push_app_id > 0
    error_message = "agent_push_app_id must be the App's numeric App ID."
  }
}

# The merge gate (brief 259, option D, chosen by the operator on 2026-12-30): agents act
# as a GitHub App, and a required check `merge-gate` refuses a production change's merge
# without the operator's approval. PENDING brief 259 sub-decisions (agent-merge-gate
# spec): both IDs below, which have no default, so no plan of envs/github runs until the
# operator has answered them and CI sets them.

variable "merge_gate_agent_app_id" {
  description = "PENDING brief 259 sub-decisions (agent-merge-gate spec): the App ID of the GitHub App the agents open and merge pull requests as (the App's identity is pending: russetleaf-agent-push, or a second App). Not a secret. The App holds no bypass on the `main` or `merge-gate` rulesets, which their postconditions check. No default."
  type        = number
  nullable    = false

  validation {
    condition     = var.merge_gate_agent_app_id > 0
    error_message = "merge_gate_agent_app_id must be the App's numeric App ID."
  }
}

variable "merge_gate_include_summarizer" {
  description = "PENDING merge-gate decision 9: whether the summarizer gets the full main ruleset (signatures, no deletion or force push, PR required) as well as merge-gate. While false (the default), russetleaf-llm-summarizer gets no `merge-gate` ruleset and nothing changes there; set to true only once the operator has answered that brief."
  type        = bool
  default     = false
  nullable    = false
}

variable "merge_gate_agent_app_merges" {
  description = "PENDING merge-gate decision 5 (agent-merge-gate spec): when true, the agents' App (var.merge_gate_agent_app_id) is an `exempt` bypass actor of the ruleset `main-updates` in the four repositories with a ruleset `main`, so it can merge non-production pull requests; the ruleset `main` and the check `merge-gate` still apply to it. False (the default) until the operator answers."
  type        = bool
  default     = false
  nullable    = false
}

variable "merge_gate_operator_bypass" {
  description = "PENDING merge-gate decision 8 (agent-merge-gate spec): when true (option B), the operator (`OrganizationAdmin`, mode `pull_request`) is the one bypass actor of the ruleset `merge-gate`. False (the default) is the spec's recommended option A: the ruleset keeps no bypass actor, and the check itself passes the operator's own pull requests."
  type        = bool
  default     = false
  nullable    = false
}

# Reserved, not yet used by any resource (PENDING merge-gate decision 7): the spec's
# recommended option A sets the organization Actions variable OPERATOR_GITHUB_USER_ID
# from this root, which the `merge-gate` check reads; the resource is added once the
# operator answers. If decision 7 is answered otherwise, this variable is removed.
variable "merge_gate_approver_id" {
  description = "PENDING merge-gate decision 7 (agent-merge-gate spec): reserved for option A's organization Actions variable OPERATOR_GITHUB_USER_ID, the numeric GitHub user ID of the approver whose review the `merge-gate` check requires on a production change. Unused until then. The ruleset `merge-gate` never names the operator by this ID: it keeps no bypass actor (PENDING merge-gate decision 8, option A), or, with var.merge_gate_operator_bypass, names the operator as `OrganizationAdmin`. Not a secret. No default."
  type        = number
  nullable    = false

  validation {
    condition     = var.merge_gate_approver_id > 0
    error_message = "merge_gate_approver_id must be a numeric GitHub user ID."
  }
}
