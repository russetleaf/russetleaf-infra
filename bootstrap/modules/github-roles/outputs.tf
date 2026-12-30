output "plan_role_arn" {
  description = "The plan role's ARN, or null."
  value       = var.plan_and_apply ? aws_iam_role.plan[0].arn : null
}

output "apply_role_arn" {
  description = "The apply role's ARN, or null."
  value       = var.plan_and_apply ? aws_iam_role.apply[0].arn : null
}

output "plan_role_name" {
  description = "The plan role's name, or null."
  value       = var.plan_and_apply ? aws_iam_role.plan[0].name : null
}

output "apply_role_name" {
  description = "The apply role's name, or null."
  value       = var.plan_and_apply ? aws_iam_role.apply[0].name : null
}

output "env_apply_role_names" {
  description = "Each environment's apply role name, by environment."
  value       = { for k, r in aws_iam_role.env_apply : k => r.name }
}

output "env_apply_subjects" {
  description = "Each environment apply role's trusted subject (sub) and repository ID, by environment."
  value       = local.env_subjects
}

output "audit_role_arn" {
  description = "The audit role's ARN."
  value       = aws_iam_role.audit.arn
}
