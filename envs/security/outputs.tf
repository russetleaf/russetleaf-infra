output "network_logs_bucket_arn" {
  description = "The Log Archive bucket of the demo VPC's flow logs and Resolver query logs; envs/aws takes it as log_archive_bucket_arn (Phase 3 step 1.3)."
  value       = module.network_logs.bucket_arn
}
