# The media distribution module's settings, checked on plans and applies with
# mocked AWS and Cloudflare providers, so the test needs no credentials (Phase 1 step
# 5.2). The IDs and ARNs below are made up.

mock_provider "aws" {
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [{
        domain_name           = "media.example.test"
        resource_record_name  = "_0000.media.example.test."
        resource_record_type  = "CNAME"
        resource_record_value = "_0000.acm-validations.aws."
      }]
    }
  }

  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn         = "arn:aws:cloudfront::111111111111:distribution/E000000000000"
      domain_name = "d0000000000000.cloudfront.net"
    }
  }
}

mock_provider "cloudflare" {}

variables {
  name               = "rl-test-media"
  domain_name        = "media.example.test"
  cloudflare_zone_id = "00000000000000000000000000000000"
  bucket = {
    name                 = "rl-test-media-abcd1234"
    arn                  = "arn:aws:s3:::rl-test-media-abcd1234"
    regional_domain_name = "rl-test-media-abcd1234.s3.us-east-1.amazonaws.com"
  }
  read_prefix = "uploads"
  web_acl_arn = "arn:aws:wafv2:us-east-1:111111111111:global/webacl/rl-test-media/00000000-0000-0000-0000-000000000000"
}

run "distribution_meets_the_controls" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.this.default_root_object != ""
    error_message = "CloudFront.1 needs a default root object."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https"
    error_message = "CloudFront.3 needs HTTPS for viewers."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this.viewer_certificate).ssl_support_method == "sni-only" && one(aws_cloudfront_distribution.this.viewer_certificate).minimum_protocol_version == "TLSv1.2_2025"
    error_message = "CloudFront.7, .8 and .15 need SNI and TLSv1.2_2025."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.web_acl_id == var.web_acl_arn
    error_message = "The Free plan and CloudFront.6 need the web ACL attached."
  }

  assert {
    condition     = toset(aws_cloudfront_distribution.this.default_cache_behavior[0].allowed_methods) == toset(["GET", "HEAD"])
    error_message = "The media is read-only: GET and HEAD only."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.default_cache_behavior[0].forwarded_values) == 0 && length(aws_cloudfront_distribution.this.ordered_cache_behavior) == 0
    error_message = "The Free plan allows no legacy ForwardedValues; one behavior only."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this.origin).origin_access_control_id == aws_cloudfront_origin_access_control.this.id && aws_cloudfront_origin_access_control.this.signing_behavior == "always"
    error_message = "The origin must be read through origin access control, always signed."
  }

  assert {
    condition     = aws_pricingplanmanager_subscription.this.plan_tier == "FREE" && toset(aws_pricingplanmanager_subscription.this.resource_arns) == toset([aws_cloudfront_distribution.this.arn, var.web_acl_arn])
    error_message = "The Free plan must cover exactly the distribution and its web ACL."
  }
}

# Applied against the mocks, so the distribution's mocked ARN and domain name are known
run "bucket_read_is_one_prefix_for_one_distribution" {
  command = apply

  assert {
    condition     = one(data.aws_iam_policy_document.bucket_read.statement).resources == toset(["arn:aws:s3:::rl-test-media-abcd1234/uploads/*"])
    error_message = "CloudFront may read only the uploads prefix."
  }

  # Step 5.2's acceptance test object, where decision 8A puts personal-data exports (the
  # bucket's root): no resource in the read statement may match it.
  assert {
    condition     = alltrue([for r in one(data.aws_iam_policy_document.bucket_read.statement).resources : !startswith("arn:aws:s3:::rl-test-media-abcd1234/wp-personal-data-exports/rl-test.zip", trimsuffix(r, "*"))])
    error_message = "CloudFront must not read the personal-data exports at the bucket's root (decision 8A)."
  }

  assert {
    condition     = one(data.aws_iam_policy_document.bucket_read.statement).actions == toset(["s3:GetObject"]) && one(one(data.aws_iam_policy_document.bucket_read.statement).principals).identifiers == toset(["cloudfront.amazonaws.com"])
    error_message = "Only CloudFront's service principal may read, and only s3:GetObject."
  }

  assert {
    condition     = one(one(data.aws_iam_policy_document.bucket_read.statement).condition).variable == "AWS:SourceArn" && one(one(one(data.aws_iam_policy_document.bucket_read.statement).condition).values) == "arn:aws:cloudfront::111111111111:distribution/E000000000000"
    error_message = "The read must be limited to this distribution's ARN."
  }
}

run "dns_only_records" {
  command = apply

  assert {
    condition     = cloudflare_dns_record.this.proxied == false && cloudflare_dns_record.this.content == "d0000000000000.cloudfront.net" && cloudflare_dns_record.this.type == "CNAME"
    error_message = "The hostname must be a DNS-only CNAME to the distribution."
  }

  assert {
    condition     = cloudflare_dns_record.certificate_validation.proxied == false && cloudflare_dns_record.certificate_validation.name == "_0000.media.example.test" && cloudflare_dns_record.certificate_validation.content == "_0000.acm-validations.aws"
    error_message = "The validation record must be DNS-only, without trailing dots."
  }
}

run "read_prefix_has_no_slashes" {
  command = plan

  variables {
    read_prefix = "uploads/"
  }

  expect_failures = [var.read_prefix]
}
