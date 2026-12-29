output "secret_arns" {
  description = "The Secrets Manager entries' ARNs, by `<namespace>/<name>`, for External Secrets' role."
  value       = { for key, secret in aws_secretsmanager_secret.app : key => secret.arn }
}

output "role_arns" {
  description = "The Pod Identity roles' ARNs: `wordpress` and `seed_job`."
  value       = { for key, role in aws_iam_role.this : key => role.arn }
}

output "seed_job_role_arn" {
  description = "The seed Job's role, which the bucket policy of russetleaf.dev's media bucket in `envs/onprem` names."
  value       = aws_iam_role.this["seed_job"].arn
}
