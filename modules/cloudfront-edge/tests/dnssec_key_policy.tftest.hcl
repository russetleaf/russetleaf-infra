# The DNSSEC key's policy, step 1.2 spec decision 1 (decided 2026-12-29: A), checked on
# a plan with mocked AWS, Cloudflare and random providers, so the test needs no
# credentials. Route 53 gets only the two statements of its "customer managed key
# permissions required for DNSSEC signing" page, each limited to this account and
# zone (aws:SourceAccount, aws:SourceArn), without the CreateKeySigningKey example's
# kms:Verify; the custodians administer the key. The key's prevent_destroy cannot be
# checked by a test (dns.tf). The IDs and ARNs below are made up.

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

run "dnssec_key_policy" {
  command = plan

  assert {
    condition     = toset([for s in data.aws_iam_policy_document.dnssec_key.statement : s.sid]) == toset(["CustodiansAdminister", "Route53DNSSECSigns", "Route53DNSSECCreatesGrant"])
    error_message = "The DNSSEC key's policy holds the custodians' statement and Route 53's two statements, and nothing more (spec 1.2 decision 1, A)."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dnssec_key.statement :
      toset(s.actions) == toset(["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign"])
      if s.sid == "Route53DNSSECSigns"
    ])
    error_message = "Route 53 may describe the key, read its public key and sign, without kms:Verify (spec 1.2 decision 1, A)."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.dnssec_key.statement : [
        for p in s.principals : p.type == "Service" && toset(p.identifiers) == toset(["dnssec-route53.amazonaws.com"])
      ] if startswith(s.sid, "Route53")
    ]))
    error_message = "Route 53's statements name only the dnssec-route53.amazonaws.com service principal."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dnssec_key.statement :
      toset(s.actions) == toset(["kms:CreateGrant"]) && anytrue([for c in s.condition : c.variable == "kms:GrantIsForAWSResource" && toset(c.values) == toset(["true"])])
      if s.sid == "Route53DNSSECCreatesGrant"
    ])
    error_message = "Route 53 may create grants on the key only for AWS resources (spec 1.2 decision 1, A)."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dnssec_key.statement :
      anytrue([for c in s.condition : c.variable == "aws:SourceAccount" && toset(c.values) == toset(["111111111111"])]) &&
      anytrue([for c in s.condition : c.variable == "aws:SourceArn" && toset(c.values) == toset(["arn:aws:route53:::hostedzone/Z0000000000000000000"])])
      if startswith(s.sid, "Route53")
    ])
    error_message = "Each of Route 53's statements is limited to this account and this zone, against the confused deputy problem (spec 1.2 decision 1, A)."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.dnssec_key.statement : [
        for p in s.principals : p.type == "AWS" && toset(p.identifiers) == toset(var.key_administrator_arns)
      ] if s.sid == "CustodiansAdminister"
    ]))
    error_message = "Only the key custodians administer the DNSSEC key."
  }

  assert {
    condition     = !anytrue([for s in data.aws_iam_policy_document.dnssec_key.statement : contains(s.actions, "kms:Verify") || contains(s.actions, "kms:*")])
    error_message = "No statement of the DNSSEC key's policy grants kms:Verify or every action."
  }
}
