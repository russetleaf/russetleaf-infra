# The values each backend's partial configuration needs (backend.hcl on the
# workstation, ignored by Git, since the key ARN holds an account ID; README).

output "state_bucket" {
  description = "The state bucket's name, for each backend's partial configuration."
  value       = aws_s3_bucket.state.bucket
}

output "state_key_arn" {
  description = "The state bucket's KMS key ARN, for each backend's kms_key_id."
  value       = aws_kms_key.state.arn
}

output "passphrase_secret_name" {
  description = "The state passphrase secret's name."
  value       = aws_secretsmanager_secret.passphrase.name
}

output "audit_roles" {
  description = "The audit role in every member account CI reaches."
  value = {
    shared     = module.roles_shared.audit_role_arn
    onprem     = module.roles_onprem.audit_role_arn
    security   = module.roles_security.audit_role_arn
    logs       = module.roles_logs.audit_role_arn
    backup     = module.roles_backup.audit_role_arn
    policytest = module.roles_policytest.audit_role_arn
    aws        = module.roles_aws.audit_role_arn
  }
}

output "cost_report_role_arn" {
  description = "The demo cost report's role in russetleaf-aws (Phase 3 step 4.2, decision 2 pending at option A), for the cost-report environment's AWS_ROLE_COST_REPORT secret."
  value       = aws_iam_role.cost_report.arn
}
