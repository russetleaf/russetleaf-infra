output "arn" {
  description = "The web ACL's ARN: a CloudFront distribution's web_acl_id, or the resource_arn of a load balancer's association."
  value       = aws_wafv2_web_acl.this.arn
}

output "id" {
  description = "The web ACL's ID."
  value       = aws_wafv2_web_acl.this.id
}

output "rule_count" {
  description = "How many rules the web ACL holds."
  value       = local.rule_count
}
