# What the manifests need (README: envsubst fills them from these outputs)

output "proxy_endpoint" {
  description = "The proxy's endpoint, which the test pod logs in to with an IAM token over TLS."
  value       = module.db.proxy_endpoint
}

output "instance_address" {
  description = "The instance's address, which the setup pod connects to straight over TLS (decision 8, B)."
  value       = data.aws_db_instance.this.address
}

output "master_user_secret_arn" {
  description = "The master user's secret that RDS manages, which only the setup pod's role reads."
  value       = module.db.master_user_secret_arn
}

output "final_snapshot_prefix" {
  description = "The final snapshot tofu destroy takes is <prefix>-<time>; the README's destroy path deletes it."
  value       = module.db.final_snapshot_prefix
}
