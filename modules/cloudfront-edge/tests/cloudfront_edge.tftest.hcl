# The edge module's settings, checked on a plan with mocked AWS, Cloudflare and random
# providers, so the test needs no credentials (Phase 3 step 1.2). The IDs and ARNs below
# are made up.

mock_provider "aws" {
  # Mocked policy documents and ARNs would be random strings, which the resources that
  # take them refuse; any valid value serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_resource "aws_route53_zone" {
    defaults = {
      arn          = "arn:aws:route53:::hostedzone/Z0000000000000000000"
      name_servers = ["ns-1.awsdns-00.com", "ns-2.awsdns-00.net", "ns-3.awsdns-00.org", "ns-4.awsdns-00.co.uk"]
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [{
        domain_name           = "aws.russetleaf.dev"
        resource_record_name  = "_0000.aws.russetleaf.dev."
        resource_record_type  = "CNAME"
        resource_record_value = "_0000.acm-validations.aws."
      }]
    }
  }

  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn = "arn:aws:cloudfront::111111111111:distribution/E000000000000"
    }
  }

  mock_resource "aws_sesv2_email_identity" {
    defaults = {
      dkim_signing_attributes = {
        tokens = ["token1", "token2", "token3"]
      }
    }
  }
}

mock_provider "cloudflare" {}

mock_provider "random" {}

variables {
  cloudflare_zone_id     = "0123456789abcdef0123456789abcdef"
  web_acl_arn            = "arn:aws:wafv2:us-east-1:111111111111:global/webacl/rl-aws-edge/00000000-0000-0000-0000-000000000000"
  ksk_name               = "rl_aws_ksk"
  key_administrator_arns = ["arn:aws:iam::111111111111:role/rl-aws-key-custodian"]
  media_bucket = {
    name                 = "rl-aws-media-abcd1234"
    arn                  = "arn:aws:s3:::rl-aws-media-abcd1234"
    regional_domain_name = "rl-aws-media-abcd1234.s3.us-east-1.amazonaws.com"
  }
  offline_bucket = {
    name                 = "rl-aws-offline-abcd1234"
    arn                  = "arn:aws:s3:::rl-aws-offline-abcd1234"
    regional_domain_name = "rl-aws-offline-abcd1234.s3.us-east-1.amazonaws.com"
  }
}

run "distribution" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.this.web_acl_id == var.web_acl_arn
    error_message = "The edge web ACL must be associated with the distribution."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.ordered_cache_behavior) == 2 && toset([for b in aws_cloudfront_distribution.this.ordered_cache_behavior : b.path_pattern]) == toset(["/wp-content/uploads/*", "/offline/*"])
    error_message = "The distribution must have the default behavior plus the media and offline behaviors, three in all (ADR 3009)."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.default_cache_behavior[0].cache_policy_id == data.aws_cloudfront_cache_policy.caching_disabled.id && aws_cloudfront_distribution.this.default_cache_behavior[0].origin_request_policy_id == data.aws_cloudfront_origin_request_policy.all_viewer_except_host_header.id
    error_message = "The default behavior must use the managed CachingDisabled and AllViewerExceptHostHeader policies."
  }

  assert {
    condition     = data.aws_cloudfront_cache_policy.caching_disabled.name == "Managed-CachingDisabled" && data.aws_cloudfront_origin_request_policy.all_viewer_except_host_header.name == "Managed-AllViewerExceptHostHeader" && data.aws_cloudfront_response_headers_policy.security_headers.name == "Managed-SecurityHeadersPolicy"
    error_message = "The policies must be AWS's managed ones (the Free plan has no custom policies)."
  }

  assert {
    condition = alltrue(concat(
      [aws_cloudfront_distribution.this.default_cache_behavior[0].response_headers_policy_id == data.aws_cloudfront_response_headers_policy.security_headers.id],
      [for b in aws_cloudfront_distribution.this.ordered_cache_behavior : b.response_headers_policy_id == data.aws_cloudfront_response_headers_policy.security_headers.id],
    ))
    error_message = "Every behavior must add the managed SecurityHeadersPolicy."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.default_cache_behavior[0].allowed_methods) == 7 && aws_cloudfront_distribution.this.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https"
    error_message = "The default behavior must allow every method, over HTTPS only."
  }

  assert {
    condition = alltrue([
      for e in aws_cloudfront_distribution.this.custom_error_response :
      e.response_code == 503 && e.response_page_path == "/offline/index.html" && e.error_caching_min_ttl == 10
    ]) && toset([for e in aws_cloudfront_distribution.this.custom_error_response : e.error_code]) == toset([502, 503, 504])
    error_message = "502, 503 and 504 must serve /offline/index.html with status 503, cached for 10 seconds."
  }

  assert {
    condition = one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "alb"
      ]).connection_timeout == 2 && one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "alb"
    ]).connection_attempts == 1
    error_message = "The origin must time out after 2 seconds with 1 attempt."
  }

  assert {
    condition = one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "alb"
      ]).custom_origin_config[0].origin_protocol_policy == "https-only" && one(one([
        for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "alb"
    ]).custom_header).name == "X-Origin-Verify"
    error_message = "The origin must be HTTPS only and carry the X-Origin-Verify header."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021" && aws_cloudfront_distribution.this.viewer_certificate[0].ssl_support_method == "sni-only"
    error_message = "Viewers must use TLS 1.2 or later, with SNI."
  }
}

run "origin_access_control" {
  command = plan

  assert {
    condition = alltrue([
      for o in aws_cloudfront_origin_access_control.this :
      o.origin_access_control_origin_type == "s3" && o.signing_behavior == "always" && o.signing_protocol == "sigv4"
    ]) && toset([for o in aws_cloudfront_origin_access_control.this : o.name]) == toset(["rl-aws-media", "rl-aws-offline"])
    error_message = "The media and offline buckets must be reached through origin access control, signed always with SigV4."
  }
}

run "free_plan" {
  command = plan

  assert {
    condition     = aws_pricingplanmanager_subscription.this.plan_family == "CloudFront" && aws_pricingplanmanager_subscription.this.plan_tier == "FREE"
    error_message = "The distribution must be on CloudFront's flat-rate Free plan (ADR 3009)."
  }

  assert {
    condition     = length(aws_pricingplanmanager_subscription.this.resource_arns) == 3 && contains(aws_pricingplanmanager_subscription.this.resource_arns, var.web_acl_arn)
    error_message = "The plan must hold the distribution, its web ACL and the hosted zone."
  }
}

run "dns_and_dnssec" {
  command = plan

  assert {
    condition     = aws_route53_zone.this.name == "aws.russetleaf.dev"
    error_message = "The zone must be aws.russetleaf.dev."
  }

  assert {
    condition     = length(cloudflare_dns_record.delegation) == 4 && alltrue([for r in cloudflare_dns_record.delegation : r.type == "NS" && r.name == "aws.russetleaf.dev" && r.zone_id == var.cloudflare_zone_id])
    error_message = "The parent zone must hold four NS records delegating aws.russetleaf.dev."
  }

  assert {
    condition     = aws_kms_key.dnssec.customer_master_key_spec == "ECC_NIST_P256" && aws_kms_key.dnssec.key_usage == "SIGN_VERIFY" && aws_kms_key.dnssec.region == "us-east-1"
    error_message = "The DNSSEC key must be an ECC_NIST_P256 signing key in us-east-1."
  }

  assert {
    condition     = aws_kms_alias.dnssec.name == "alias/rl-aws-dnssec"
    error_message = "The DNSSEC key's alias must follow the naming standard."
  }

  assert {
    condition     = aws_route53_key_signing_key.this.status == "ACTIVE" && aws_route53_hosted_zone_dnssec.this.signing_status == "SIGNING"
    error_message = "The zone must be signed with an active key-signing key."
  }

  assert {
    condition     = cloudflare_dns_record.ds.type == "DS" && cloudflare_dns_record.ds.name == "aws.russetleaf.dev"
    error_message = "The parent zone must hold the DS record."
  }

  assert {
    condition     = toset([for r in aws_route53_record.site : r.type]) == toset(["A", "AAAA"])
    error_message = "The site's A and AAAA alias records must point at the distribution."
  }
}

run "certificates" {
  command = plan

  assert {
    condition     = aws_acm_certificate.this["cloudfront"].domain_name == "aws.russetleaf.dev" && aws_acm_certificate.this["cloudfront"].region == "us-east-1"
    error_message = "CloudFront's certificate must be for aws.russetleaf.dev, in us-east-1."
  }

  assert {
    condition     = aws_acm_certificate.this["origin"].domain_name == "origin.aws.russetleaf.dev" && aws_acm_certificate.this["origin"].validation_method == "DNS"
    error_message = "The origin's certificate must be for origin.aws.russetleaf.dev, validated through DNS."
  }
}

run "secret_ses_and_rds_key" {
  command = plan

  assert {
    condition     = aws_secretsmanager_secret.origin_verify.name == "rl/aws/edge/origin-verify"
    error_message = "The origin secret's name must follow the naming standard."
  }

  assert {
    condition     = aws_sesv2_email_identity.this.email_identity == "aws.russetleaf.dev" && length(aws_route53_record.ses_dkim) == 3
    error_message = "The SES identity must be aws.russetleaf.dev, with its three DKIM records."
  }

  assert {
    condition     = aws_route53_record.ses_dkim[0].records == toset(["token1.dkim.amazonses.com"]) && aws_route53_record.ses_dkim[0].name == "token1._domainkey.aws.russetleaf.dev"
    error_message = "Each DKIM record must be <token>._domainkey CNAME <token>.dkim.amazonses.com."
  }

  assert {
    condition     = aws_kms_alias.rds.name == "alias/rl-aws-rds" && aws_kms_key.rds.enable_key_rotation
    error_message = "The RDS key must be alias/rl-aws-rds, with rotation on."
  }

  assert {
    condition     = local.rds_via_service == "rds.us-east-1.amazonaws.com"
    error_message = "The RDS key must be usable only through RDS in the stack's Region."
  }

  # Step 1.6 spec decision 6 (decided 2026-12-29: B): the key also encrypts Valkey at
  # rest, through ElastiCache only, which names both ViaService endpoints
  assert {
    condition     = local.elasticache_via_services == ["elasticache.us-east-1.amazonaws.com", "dax.us-east-1.amazonaws.com"]
    error_message = "ElastiCache's use of the RDS key must name both its ViaService endpoints in the stack's Region."
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.rds_key.statement : s
      if contains(["ElastiCacheUses", "ElastiCacheCreatesGrants"], s.sid) && anytrue([for c in s.condition : c.variable == "kms:ViaService" && toset(c.values) == toset(local.elasticache_via_services)])
    ]) == 2
    error_message = "The RDS key's policy must let ElastiCache use the key and create its grants, each limited by kms:ViaService to both ElastiCache endpoints."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.rds_key.statement : anytrue([for c in s.condition : c.variable == "kms:CallerAccount" && toset(c.values) == toset(["111111111111"])])
      if s.sid == "ElastiCacheUses"
    ])
    error_message = "ElastiCache's use of the key must be limited to callers in this account."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.rds_key.statement : anytrue([for c in s.condition : c.variable == "kms:GrantIsForAWSResource" && toset(c.values) == toset(["true"])])
      if s.sid == "ElastiCacheCreatesGrants"
    ])
    error_message = "ElastiCache may create grants on the key only for AWS resources."
  }

  assert {
    condition     = strcontains(aws_kms_key.rds.description, "Valkey")
    error_message = "The RDS key's description must name both its uses."
  }
}

run "origin_certificate_other_region" {
  command = plan

  variables {
    origin_certificate_region = "us-west-2"
  }

  assert {
    condition     = aws_acm_certificate.this["origin"].region == "us-west-2" && aws_acm_certificate.this["cloudfront"].region == "us-east-1"
    error_message = "The origin's certificate must follow the ALB's Region; CloudFront's stays in us-east-1."
  }
}

run "account_root_refused_as_custodian" {
  command = plan

  variables {
    key_administrator_arns = ["arn:aws:iam::111111111111:root"]
  }

  expect_failures = [var.key_administrator_arns]
}

run "no_custodians_refused" {
  command = plan

  variables {
    key_administrator_arns = []
  }

  expect_failures = [var.key_administrator_arns]
}
