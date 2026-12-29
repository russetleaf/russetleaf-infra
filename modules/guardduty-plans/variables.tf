variable "target_policy" {
  description = "The GuardDutyProtectionPlans policy as it is to be once every plan in it has been rolled out, as JSON (envs/security/policies/guardduty-protection-plans.json)."
  type        = string
}

variable "staged_plans" {
  description = "Protection plans enabled in target_policy that are still being tried on the Policy Staging OU: disabled in the policy on the root, enabled only in the Policy Staging OU's own policy. Empty once every plan is rolled out."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.staged_plans, "foundational")
    error_message = "Foundational detection is never staged: every other plan needs it in the same Region block."
  }
}
