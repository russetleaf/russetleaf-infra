output "distribution_arn" {
  description = "The distribution's ARN: the resource ID of its Security Hub findings."
  value       = aws_cloudfront_distribution.this.arn
}

output "distribution_id" {
  description = "The distribution's ID, which envs/security's suppression of CloudFront.4, .5 and .17 takes (step 5.2 spec, decision 7A)."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_domain_name" {
  description = "The distribution's own domain name, <id>.cloudfront.net, the target of the CNAME."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "bucket_policy_json" {
  description = "The bucket policy statement that lets only this distribution read read_prefix, for module s3-bucket's policy_documents."
  value       = data.aws_iam_policy_document.bucket_read.json
}

output "certificate_arn" {
  description = "The validated ACM certificate's ARN."
  value       = aws_acm_certificate_validation.this.certificate_arn
}
