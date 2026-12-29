# What envs/aws reads from this stack (plan step 1.2: the zone ID, the certificate
# ARNs, the secret's ARN, the bucket names and the RDS key's ARN), through a
# terraform_remote_state data source on this root's state key

output "zone_id" {
  description = "The aws.russetleaf.dev hosted zone's ID, for envs/aws's records (ExternalDNS, the origin record)."
  value       = module.edge.zone_id
}

output "cloudfront_certificate_arn" {
  description = "The validated us-east-1 certificate for aws.russetleaf.dev, used by CloudFront."
  value       = module.edge.cloudfront_certificate_arn
}

output "origin_certificate_arn" {
  description = "The validated certificate for origin.aws.russetleaf.dev, for the ALB's HTTPS listener."
  value       = module.edge.origin_certificate_arn
}

output "distribution_id" {
  description = "The CloudFront distribution's ID."
  value       = module.edge.distribution_id
}

output "origin_verify_header_name" {
  description = "The header that carries the origin secret, which the ALB's listener rule checks."
  value       = module.edge.origin_verify_header_name
}

output "origin_verify_secret_arn" {
  description = "The Secrets Manager entry rl/aws/edge/origin-verify, which holds the origin secret's value."
  value       = module.edge.origin_verify_secret_arn
}

output "bucket_names" {
  description = "The five buckets' names, by purpose: offline, media, loki, tempo and db_backups."
  value       = local.bucket_names
}

output "rds_kms_key_arn" {
  description = "The RDS key's ARN (alias/rl-aws-rds), for envs/aws's DB instance (storage_encrypted) and Valkey replication group (kms_key_id)."
  value       = module.edge.rds_kms_key_arn
}

output "db_backups_kms_key_arn" {
  description = "The database dumps' key's ARN (alias/rl-aws-db-backups), for the dump and restore roles' IAM policies."
  value       = aws_kms_key.db_backups.arn
}

output "secrets_kms_key_arn" {
  description = "The demo stack's secrets key's ARN (alias/rl-aws-secrets), for envs/aws's Secrets Manager entries (kms_key_id), the DB instance's master_user_secret_kms_key_id and the readers' kms:Decrypt (step 1.6 decision 7: B)."
  value       = aws_kms_key.secrets.arn
}

output "edge_web_acl_arn" {
  description = "The edge web ACL rl-aws-edge's ARN."
  value       = module.edge_web_acl.arn
}

output "ses_identity_arn" {
  description = "The SES domain identity's ARN, for the production-access request and step 3.1's mail."
  value       = module.edge.ses_identity_arn
}
