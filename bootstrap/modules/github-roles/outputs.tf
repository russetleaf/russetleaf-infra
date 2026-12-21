output "plan_role_arn" {
  description = "The plan role's ARN, or null."
  value       = var.plan_and_apply ? aws_iam_role.plan[0].arn : null
}

output "apply_role_arn" {
  description = "The apply role's ARN, or null."
  value       = var.plan_and_apply ? aws_iam_role.apply[0].arn : null
}

output "audit_role_arn" {
  description = "The audit role's ARN."
  value       = aws_iam_role.audit.arn
}
