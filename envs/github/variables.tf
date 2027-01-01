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

# Merge-gate decision 8, answered A on 2026-12-30: the check's pass for the operator's own
# pull requests is on (`--operator-prs pass`), since its two prerequisites are in force;
# without that pass the ruleset `merge-gate` would block every production pull request
# the operator opens. Setting the default back to false and applying removes the ruleset
# `merge-gate` and the App's exemption on `main-updates` (the rollback).
variable "merge_gate_operator_path_ready" {
  description = "Merge-gate decision 8, answer A: true, since the `rl-operator` account (merge-gate decision 2, answer A; its name by merge-gate decision 17, answered A on 2026-12-30) and the `agent-branches` ruleset are in force and the check runs with `--operator-prs pass`. While it is true (the default), the ruleset `merge-gate` (rulesets.tf) is created in the five repositories with a ruleset `main`, and the agents' App is `exempt` on `main-updates` in the four public repositories (merge-gate decision 5, answered A on 2026-12-30), applied after the ruleset `merge-gate` it rests on. Set to false only to roll back: the ruleset `merge-gate` then has an empty for_each and the App's exemption is removed; the rest of the root is unaffected."
  type        = bool
  default     = true
  nullable    = false
}
