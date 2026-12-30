output "secret_arns" {
  description = "The Secrets Manager entries' ARNs, by `<namespace>/<name>`, for External Secrets' role."
  value       = { for key, secret in aws_secretsmanager_secret.app : key => secret.arn }
}

output "role_arns" {
  description = "The Pod Identity roles' ARNs: `wordpress`, `seed_job` and `db_setup`."
  value       = { for key, role in aws_iam_role.this : key => role.arn }
}

output "seed_job_role_arn" {
  description = "The seed Job's role, which the bucket policy of russetleaf.dev's media bucket in `envs/onprem` names."
  value       = aws_iam_role.this["seed_job"].arn
}

output "db_setup_role_arn" {
  description = "The db-setup Job's role, `rl-aws-db-setup-secrets`, which the secrets key's policy names as a reader (step 1.6 decision 7, B)."
  value       = aws_iam_role.this["db_setup"].arn
}
