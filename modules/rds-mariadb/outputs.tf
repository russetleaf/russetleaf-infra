output "instance_identifier" {
  description = "The DB instance's identifier."
  value       = aws_db_instance.this.identifier
}

output "instance_arn" {
  description = "The DB instance's ARN."
  value       = aws_db_instance.this.arn
}

output "instance_resource_id" {
  description = "The DB instance's resource ID (db-...), which an rds-db:connect on the instance names."
  value       = aws_db_instance.this.resource_id
}

output "instance_address" {
  description = "The DB instance's address, which the db-setup Job connects to straight over TLS (spec decision 8, B; step 3.1)."
  value       = aws_db_instance.this.address
}

output "master_user_secret_arn" {
  description = "The RDS-managed master secret, read by the db-setup Job (step 3.1)."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "proxy_endpoint" {
  description = "The proxy's endpoint, which WordPress and the Jobs connect to on 3306."
  value       = aws_db_proxy.this.endpoint
}

output "proxy_arn" {
  description = "The proxy's ARN."
  value       = aws_db_proxy.this.arn
}

output "proxy_resource_id" {
  description = "The proxy's resource ID (prx-...), which the clients' rds-db:connect names: `arn:aws:rds-db:<region>:<account>:dbuser:<proxy_resource_id>/<user>` (step 1.7)."
  value       = local.proxy_resource_id
}

output "app_secret_arn" {
  description = "The application user's secret under `SECRETS`; null under `IAM_AUTH`."
  value       = local.iam_auth ? null : aws_secretsmanager_secret.app[0].arn
}

output "proxy_security_group_id" {
  description = "The proxy's security group."
  value       = aws_security_group.proxy.id
}

output "db_security_group_id" {
  description = "The instance's security group."
  value       = aws_security_group.db.id
}

output "restored_from_snapshot" {
  description = "The final snapshot the instance was planned to restore from; null when it starts empty."
  value       = local.restore_snapshot
}

output "final_snapshot_prefix" {
  description = "The final snapshots' name prefix, which the housekeeping of step 1.6 decision 4 matches."
  value       = var.final_snapshot_prefix
}
