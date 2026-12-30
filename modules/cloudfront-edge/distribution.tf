# The always-on CloudFront distribution for aws.russetleaf.dev on the flat-rate Free
# plan (ADR 3009): three behaviors within the plan's five, AWS's managed policies only
# (the plan has no custom ones), the edge web ACL, and the offline page with status 503
# whenever the demo stack is down. The distribution has prevent_destroy.

data "aws_cloudfront_cache_policy" "caching_disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host_header" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_cloudfront_response_headers_policy" "security_headers" {
  name = "Managed-SecurityHeadersPolicy"
}

locals {
  origin_id  = "alb"
  media_id   = "media"
  offline_id = "offline"

  origin_verify_header = "X-Origin-Verify"
}

resource "aws_cloudfront_origin_access_control" "this" {
  for_each = toset([local.media_id, local.offline_id])

  name                              = "rl-${var.scope}-${each.key}"
  description                       = "CloudFront reads the ${each.key} bucket (russetleaf-infra modules/cloudfront-edge)"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "this" {
  # checkov:skip=CKV_AWS_86:ADR 3009 puts the distribution on the flat-rate Free plan, which has no CloudFront access logs ("No WAF or CloudFront access logs at the edge"); the ALB's logs and WAF logs cover demos
  # checkov:skip=CKV_AWS_310:One origin by design: when it fails, the 502, 503 and 504 error responses serve the offline page from S3 instead of an origin group
  # checkov:skip=CKV_AWS_374:The site is public worldwide; no geographic restriction
  # checkov:skip=CKV_AWS_305:No default root object: WordPress serves the root path itself
  # checkov:skip=CKV2_AWS_47:The web ACL comes from module waf-web-acl, whose edge rules include known bad inputs (Log4j)
  enabled         = true
  comment         = "rl-${var.scope}-edge"
  aliases         = [var.domain_name]
  is_ipv6_enabled = true
  http_version    = "http2and3"
  web_acl_id      = var.web_acl_arn

  # The ALB, reached only over HTTPS and only with the secret header, which the ALB's
  # listener rule checks so that nothing can bypass CloudFront and its web ACL
  origin {
    origin_id           = local.origin_id
    domain_name         = var.origin_domain_name
    connection_timeout  = var.origin_connection_timeout
    connection_attempts = var.origin_connection_attempts

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }

    custom_header {
      name  = local.origin_verify_header
      value = random_password.origin_verify.result
    }
  }

  origin {
    origin_id                = local.media_id
    domain_name              = var.media_bucket.regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this[local.media_id].id
  }

  origin {
    origin_id                = local.offline_id
    domain_name              = var.offline_bucket.regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this[local.offline_id].id
  }

  # Everything else goes to WordPress, uncached, with cookies and query strings but not
  # Host, so the ALB sees its own origin hostname
  default_cache_behavior {
    target_origin_id           = local.origin_id
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_viewer_except_host_header.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security_headers.id
  }

  ordered_cache_behavior {
    path_pattern               = "/wp-content/uploads/*"
    target_origin_id           = local.media_id
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security_headers.id
  }

  ordered_cache_behavior {
    path_pattern               = "/offline/*"
    target_origin_id           = local.offline_id
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security_headers.id
  }

  # The offline page, with status 503, whenever the origin is down or unreachable
  dynamic "custom_error_response" {
    for_each = toset([502, 503, 504])
    content {
      error_code            = custom_error_response.value
      response_code         = 503
      response_page_path    = var.offline_page_path
      error_caching_min_ttl = var.error_caching_seconds
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.this["cloudfront"].certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# The flat-rate Free plan, with the distribution, its web ACL and the hosted zone,
# whose cost the plan covers (ADR 3009); the provider manages the subscription, so no
# CLI step is needed
resource "aws_pricingplanmanager_subscription" "this" {
  plan_family = "CloudFront"
  plan_tier   = var.pricing_plan_tier
  resource_arns = [
    aws_cloudfront_distribution.this.arn,
    var.web_acl_arn,
    aws_route53_zone.this.arn,
  ]
}

# Bucket policy statements for the two buckets CloudFront serves, for module
# s3-bucket's policy_documents: CloudFront may read only its own path in each bucket,
# and only for this distribution
data "aws_iam_policy_document" "bucket_read" {
  for_each = {
    (local.media_id)   = { arn = var.media_bucket.arn, prefix = "wp-content/uploads" }
    (local.offline_id) = { arn = var.offline_bucket.arn, prefix = "offline" }
  }

  statement {
    sid       = "CloudFrontReads"
    actions   = ["s3:GetObject"]
    resources = ["${each.value.arn}/${each.value.prefix}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.this.arn]
    }
  }
}
