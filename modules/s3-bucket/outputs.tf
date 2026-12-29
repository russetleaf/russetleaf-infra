output "name" {
  description = "The bucket's name."
  value       = aws_s3_bucket.this.id
}

output "arn" {
  description = "The bucket's ARN."
  value       = aws_s3_bucket.this.arn
}

output "regional_domain_name" {
  description = "The bucket's Region-specific domain name, <name>.s3.<region>.amazonaws.com: the origin of a CloudFront distribution with origin access control."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}
