output "bucket_arn" {
  description = "The bucket's ARN, which envs/aws passes to modules/vpc-network as log_archive_bucket_arn."
  value       = aws_s3_bucket.this.arn
}

output "bucket_name" {
  description = "The bucket's name."
  value       = aws_s3_bucket.this.bucket
}
