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
# without the operator's approval. The App is russetleaf-agent-push (agent-merge-gate
# spec, decision 3, answered A on 2026-12-30), so its ID is var.agent_push_app_id above.

variable "merge_gate_include_summarizer" {
  description = "PENDING merge-gate decision 9: whether the summarizer gets the full main ruleset (signatures, no deletion or force push, PR required) as well as merge-gate. While false (the default), russetleaf-llm-summarizer gets no `merge-gate` ruleset and nothing changes there; set to true only once the operator has answered that brief."
  type        = bool
  default     = false
  nullable    = false
}

variable "merge_gate_agent_app_merges" {
  description = "PENDING merge-gate decision 5 (agent-merge-gate spec): when true, the agents' App (var.agent_push_app_id, merge-gate decision 3, answer A) is an `exempt` bypass actor of the ruleset `main-updates` in the four repositories with a ruleset `main`, so it can merge non-production pull requests; the ruleset `main` and the check `merge-gate` still apply to it. False (the default) until the operator answers."
  type        = bool
  default     = false
  nullable    = false
}

# Merge-gate decision 8, answered A on 2026-12-30: the check's pass for the operator's own
# pull requests stays off until its two prerequisites are in force, and without that pass
# the ruleset `merge-gate` blocks every production pull request the operator opens.
variable "merge_gate_operator_path_ready" {
  description = "Merge-gate decision 8, answer A: true only once the `rl-operator` account (merge-gate decision 2, answer A) and the `agent-branches` ruleset are in force, so the check's pass for the operator's own pull requests can be turned on. While this is false (the default), the ruleset `merge-gate` (rulesets.tf) has an empty for_each, so it is not created and the rest of the root is unaffected."
  type        = bool
  default     = false
  nullable    = false
}
