# A private S3 bucket's objects served under one hostname by CloudFront with origin
# access control (Phase 1 step 5.2 spec, decision 1A): AWS's documented pattern for a
# private bucket behind a CDN ("We recommend that you use OAC"). The bucket stays
# private; the policy statement this module returns (output bucket_policy_json, for
# module s3-bucket's policy_documents) lets only this distribution read only
# read_prefix. The certificate is in ACM in us-east-1 (CloudFront's Region for
# certificates), validated by a record in Cloudflare that stays, since ACM renews only
# while it resolves; the hostname is a DNS-only CNAME, so CloudFront alone serves it.
# The distribution is on CloudFront's flat-rate Free plan ($0 a month, "with no overage
# charges"), which allows AWS's managed policies only, no legacy ForwardedValues and no
# CloudFront access logs, and requires a web ACL.

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_response_headers_policy" "security_headers" {
  count = var.security_headers ? 1 : 0

  name = "Managed-SecurityHeadersPolicy"
}

locals {
  origin_id = "s3"
}

resource "aws_acm_certificate" "this" {
  region            = "us-east-1"
  domain_name       = var.domain_name
  validation_method = "DNS"

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  # The Name tag waits for the naming standard's row for ACM certificates, proposed in
  # the step 5.2 spec as rl-<scope>-<purpose> (decision 16, proposed in
  # russetleaf-docs pull request 527, pending)
  tags = {
    Name = var.name
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ACM gives the record with trailing dots; Cloudflare stores names and targets without
# them, so they are trimmed to keep the plan free of changes
resource "cloudflare_dns_record" "certificate_validation" {
  zone_id = var.cloudflare_zone_id
  name    = trimsuffix(one(aws_acm_certificate.this.domain_validation_options).resource_record_name, ".")
  type    = one(aws_acm_certificate.this.domain_validation_options).resource_record_type
  content = trimsuffix(one(aws_acm_certificate.this.domain_validation_options).resource_record_value, ".")
  proxied = false
  ttl     = 1
  comment = "ACM validation for ${var.domain_name}; kept, since ACM renews only while it resolves (russetleaf-infra modules/cloudfront-media)"
}

resource "aws_acm_certificate_validation" "this" {
  region                  = "us-east-1"
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [one(aws_acm_certificate.this.domain_validation_options).resource_record_name]

  depends_on = [cloudflare_dns_record.certificate_validation]
}

resource "aws_cloudfront_origin_access_control" "this" {
  name                              = var.name
  description                       = "CloudFront reads ${var.bucket.name}/${var.read_prefix}/ (russetleaf-infra modules/cloudfront-media)"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "this" {
  # checkov:skip=CKV_AWS_86:Requirement: the flat-rate Free plan this distribution must use (step 5.2 spec, decision 1A) offers no CloudFront access logs, and legacy logging needs a bucket with ACLs enabled, which the bucket module never makes. Scope: this distribution only; CloudFront.5 is suppressed for its ARN alone and stays on for every other distribution (decision 7A). Controls: the media bucket's S3 server access logs record every object the distribution fetches (each cache miss), the web ACL keeps CloudWatch metrics and sampled requests on every rule, and the organization trail records every change to the distribution
  # checkov:skip=CKV_AWS_310:Requirement: origin failover needs an origin group, a Premium-plan feature, and the Free plan this distribution must use (step 5.2 spec, decision 1A) has none. Scope: this distribution only; CloudFront.4 is suppressed for its ARN alone and stays on for every other distribution (decision 7A). Controls: the one origin is the versioned media bucket, which keeps every image if the distribution fails, and an apply of envs/onprem recreates the distribution from code
  # checkov:skip=CKV_AWS_374:PENDING 5.2 decision 13 (geographic restriction on the media distribution, pending the operator). As built: off, since the site's media is public worldwide; not recorded as accepted until the operator answers
  # checkov:skip=CKV2_AWS_47:The web ACL comes from module waf-web-acl, whose known bad inputs group (Log4j) the caller turns on
  enabled             = true
  comment             = var.name
  aliases             = [var.domain_name]
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  web_acl_id          = var.web_acl_arn
  default_root_object = "index.html" # CloudFront.1; no such object exists, so / answers 403

  origin {
    origin_id                = local.origin_id
    domain_name              = var.bucket.regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
  }

  # The provider requires a default behavior; it is the only one. GET and HEAD only,
  # AWS's managed CachingOptimized policy, no ForwardedValues and no custom policies
  # (the Free plan has none)
  default_cache_behavior {
    target_origin_id           = local.origin_id
    viewer_protocol_policy     = "redirect-to-https" # CloudFront.3
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = var.security_headers ? data.aws_cloudfront_response_headers_policy.security_headers[0].id : null
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  # SNI only (CloudFront.7, .8); TLSv1.2_2025, since CloudFront.15 accepts only
  # TLSv1.2_2025 and TLSv1.3_2025 and the provider's default is TLSv1
  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.this.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2025"
  }

  # No prevent_destroy: while the pricing plan subscription covers it, CloudFront
  # refuses to delete it or to remove or replace its web ACL, and the module's tests
  # apply against mocked providers and must clean up (step 5.2 spec, decision 20,
  # proposed in russetleaf-docs pull request 527, pending)
}

# The flat-rate plan for exactly one distribution and exactly one web ACL; destroying
# it ends the subscription at once, so no console step is needed either way
resource "aws_pricingplanmanager_subscription" "this" {
  plan_family   = "CloudFront"
  plan_tier     = "FREE"
  resource_arns = [aws_cloudfront_distribution.this.arn, var.web_acl_arn]
}

# The bucket policy statement: s3:GetObject on read_prefix only, to CloudFront's service
# principal for this distribution only (AWS:SourceArn), so a request through the
# distribution for any other key gets 403. A fixed service principal with a fixed
# source ARN is not public for Block Public Access, and IdentityPerimeter excepts AWS
# service principals (AWS policy tests, 2026-12-20: "CloudFront: 200")
data "aws_iam_policy_document" "bucket_read" {
  statement {
    sid       = "CloudFrontReads"
    actions   = ["s3:GetObject"]
    resources = ["${var.bucket.arn}/${var.read_prefix}/*"]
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

# The hostname, DNS-only, so CloudFront and its web ACL serve the media, not Cloudflare
resource "cloudflare_dns_record" "this" {
  zone_id = var.cloudflare_zone_id
  name    = var.domain_name
  type    = "CNAME"
  content = aws_cloudfront_distribution.this.domain_name
  proxied = false
  ttl     = 1
  comment = "CloudFront distribution ${var.name}; DNS only (russetleaf-infra modules/cloudfront-media)"
}
