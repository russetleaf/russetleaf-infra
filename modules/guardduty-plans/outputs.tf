output "root_content" {
  description = "The policy for the root: the target, with every staged plan disabled."
  value       = jsonencode(local.live)

  precondition {
    condition     = local.staged_plans_valid
    error_message = "Every staged plan must be enabled in every Region block of the target policy."
  }
}

output "staging_content" {
  description = "The policy for the Policy Staging OU while any plan is staged (the target itself), or null when none is."
  value       = length(var.staged_plans) > 0 ? jsonencode(local.target) : null
}

output "root_enabled_plans" {
  description = "The plans the root's policy enables, in us-east-1's block, sorted, for the policy's description."
  value       = sort([for plan, settings in local.live.guardduty.enablement["us-east-1"] : plan if settings.status["@@assign"] == "enabled"])
}
