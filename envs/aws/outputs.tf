# The network's values that the later steps' resources in this root read (the EKS
# cluster in step 1.4, the databases and caches in step 1.6)

output "vpc_id" {
  description = "The demo VPC's ID."
  value       = module.network.vpc_id
}

output "private_subnet_ids" {
  description = "The private subnets' IDs, in zone order a, b, c: the nodes, databases and caches."
  value       = module.network.private_subnet_ids
}

output "public_subnet_ids" {
  description = "The public subnets' IDs, in zone order a, b, c: the internet-facing load balancer."
  value       = module.network.public_subnet_ids
}

output "endpoint_security_group_id" {
  description = "The interface endpoints' security group."
  value       = module.network.endpoint_security_group_id
}

# The database's and the cache's values that steps 1.7 (the application's roles and
# alarms) and 3.1 (the WordPress overlay and the db-setup Job) read

output "db_proxy_endpoint" {
  description = "RDS Proxy's endpoint, which WordPress connects to on 3306 with IAM tokens over TLS."
  value       = module.database.proxy_endpoint
}

output "db_proxy_resource_id" {
  description = "RDS Proxy's resource ID (prx-...), which WordPress's rds-db:connect names (step 1.7)."
  value       = module.database.proxy_resource_id
}

output "db_instance_identifier" {
  description = "The DB instance's identifier, rl-aws-wordpress, for the step 1.7 alarms."
  value       = module.database.instance_identifier
}

output "db_instance_address" {
  description = "The DB instance's address, which step 3.1's db-setup Job connects to straight over TLS with the master secret (step 1.6 decision 8, B)."
  value       = module.database.instance_address
}

output "db_master_user_secret_arn" {
  description = "The master user's secret that RDS manages, which only the db-setup Job's role reads (step 1.6 decision 8, B; step 3.1)."
  value       = module.database.master_user_secret_arn
}

output "db_app_secret_arn" {
  description = "The wordpress user's secret under SECRETS (the spike's fail branch); null under IAM_AUTH."
  value       = module.database.app_secret_arn
}

output "db_restored_from_snapshot" {
  description = "The final snapshot the instance was planned to restore from; null when it starts empty."
  value       = module.database.restored_from_snapshot
}

output "valkey_primary_endpoint" {
  description = "The Valkey replication group's primary endpoint, which WordPress connects to over TLS on 6379."
  value       = module.cache.primary_endpoint
}

output "valkey_replication_group_id" {
  description = "The Valkey replication group's ID, rl-aws-valkey, for the step 1.7 alarms."
  value       = module.cache.replication_group_id
}

output "valkey_token_secret_arn" {
  description = "The Valkey AUTH token's secret, new with every demo, synced by External Secrets (step 1.7)."
  value       = module.cache.token_secret_arn
}
