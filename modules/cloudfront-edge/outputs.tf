output "zone_id" {
  description = "The hosted zone's ID, for envs/aws's records (ExternalDNS, origin)."
  value       = aws_route53_zone.this.zone_id
}

output "zone_name_servers" {
  description = "The hosted zone's four name servers, delegated from Cloudflare."
  value       = aws_route53_zone.this.name_servers
}

output "cloudfront_certificate_arn" {
  description = "The validated us-east-1 certificate for domain_name, used by CloudFront."
  value       = aws_acm_certificate_validation.this["cloudfront"].certificate_arn
}

output "origin_certificate_arn" {
  description = "The validated certificate for origin_domain_name, for the ALB's HTTPS listener."
  value       = aws_acm_certificate_validation.this["origin"].certificate_arn
}

output "distribution_id" {
  description = "The CloudFront distribution's ID."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_arn" {
  description = "The CloudFront distribution's ARN."
  value       = aws_cloudfront_distribution.this.arn
}

output "distribution_domain_name" {
  description = "The distribution's cloudfront.net hostname."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "origin_verify_header_name" {
  description = "The header that carries the origin secret, which the ALB's listener rule checks."
  value       = local.origin_verify_header
}

output "origin_verify_secret_arn" {
  description = "The Secrets Manager entry that holds the origin secret's value."
  value       = aws_secretsmanager_secret.origin_verify.arn
}

output "media_bucket_policy_json" {
  description = "The media bucket's CloudFront read statement, for module s3-bucket's policy_documents."
  value       = data.aws_iam_policy_document.bucket_read[local.media_id].json
}

output "offline_bucket_policy_json" {
  description = "The offline-page bucket's CloudFront read statement, for module s3-bucket's policy_documents."
  value       = data.aws_iam_policy_document.bucket_read[local.offline_id].json
}

output "rds_kms_key_arn" {
  description = "The RDS customer-managed key's ARN, for envs/aws's DB instance (storage_encrypted) and Valkey replication group (kms_key_id)."
  value       = aws_kms_key.rds.arn
}

output "dnssec_kms_key_arn" {
  description = "The DNSSEC signing key's ARN."
  value       = aws_kms_key.dnssec.arn
}

output "ses_identity_arn" {
  description = "The SES domain identity's ARN."
  value       = aws_sesv2_email_identity.this.arn
}

output "pricing_plan_status" {
  description = "The flat-rate plan subscription's status."
  value       = aws_pricingplanmanager_subscription.this.status
}
