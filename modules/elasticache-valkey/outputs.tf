output "primary_endpoint" {
  description = "The replication group's primary endpoint, which WordPress connects to over TLS on 6379."
  value       = aws_elasticache_replication_group.this.primary_endpoint_address
}

output "reader_endpoint" {
  description = "The replication group's reader endpoint."
  value       = aws_elasticache_replication_group.this.reader_endpoint_address
}

output "replication_group_id" {
  description = "The replication group's ID, for the step 1.7 alarms."
  value       = aws_elasticache_replication_group.this.id
}

output "token_secret_arn" {
  description = "The AUTH token's secret, synced by External Secrets (step 1.7)."
  value       = aws_secretsmanager_secret.token.arn
}

output "security_group_id" {
  description = "Valkey's security group."
  value       = aws_security_group.this.id
}
