# The aws.russetleaf.dev hosted zone, delegated from the russetleaf.dev zone at
# Cloudflare with NS records, and signed with DNSSEC, whose DS record goes in the same
# parent zone, so the chain of trust runs from .dev through russetleaf.dev to the
# subdomain (ADR 3010). The zone has prevent_destroy (Phase 3 step 1.2).

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  key_administrators = var.key_administrator_arns

  # Administration only: no Encrypt, Decrypt, ReEncrypt, GenerateDataKey, Sign or
  # CreateGrant, so the custodians cannot use either key (ADR 1043), as envs/onprem's
  # backup key
  key_admin_actions = [
    "kms:CancelKeyDeletion",
    "kms:CreateAlias",
    "kms:DeleteAlias",
    "kms:DescribeKey",
    "kms:DisableKey",
    "kms:DisableKeyRotation",
    "kms:EnableKey",
    "kms:EnableKeyRotation",
    "kms:GetKeyPolicy",
    "kms:GetKeyRotationStatus",
    "kms:GetPublicKey",
    "kms:ListAliases",
    "kms:ListGrants",
    "kms:ListKeyPolicies",
    "kms:ListResourceTags",
    "kms:PutKeyPolicy",
    "kms:RetireGrant",
    "kms:RevokeGrant",
    "kms:RotateKeyOnDemand",
    "kms:ScheduleKeyDeletion",
    "kms:TagResource",
    "kms:UntagResource",
    "kms:UpdateAlias",
    "kms:UpdateKeyDescription",
  ]
}

resource "aws_route53_zone" "this" {
  # The skip below is decided A by the operator, spec 1.2 decision 4 (2026-12-29, russetleaf-docs #560)
  # checkov:skip=CKV2_AWS_39:Decided A (spec 1.2 decision 4): no query logging; the zone serves only the site's own records, Route 53's CloudWatch query metrics count its lookups, its records change only through reviewed pull requests, and no personal data is held
  name    = var.domain_name
  comment = "rl-${var.scope}-zone (russetleaf-infra modules/cloudfront-edge)"

  lifecycle {
    prevent_destroy = true
  }
}

# The delegation: the zone's four name servers as NS records for the subdomain in the
# parent zone. Route 53 gives every public hosted zone four, so count is known at plan
resource "cloudflare_dns_record" "delegation" {
  count = 4

  zone_id = var.cloudflare_zone_id
  name    = var.domain_name
  type    = "NS"
  content = aws_route53_zone.this.name_servers[count.index]
  ttl     = 86400
  comment = "Delegation to Route 53 (russetleaf-infra modules/cloudfront-edge)"
}

# DNSSEC signing: Route 53 needs an asymmetric ECC_NIST_P256 signing key in us-east-1,
# which it uses through the dnssec-route53.amazonaws.com principal with the statements
# of Route 53's "customer managed key permissions required for DNSSEC signing",
# limited to this zone and account (aws:SourceAccount, aws:SourceArn) against the
# confused deputy problem.
# This policy is option A of spec 1.2 decision 1 (the DNSSEC key's protection and key
# policy), answered A by the operator on 2026-12-29 (russetleaf-docs #549)
data "aws_iam_policy_document" "dnssec_key" {
  # checkov:skip=CKV_AWS_109:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_111:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_356:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  statement {
    sid       = "CustodiansAdminister"
    actions   = local.key_admin_actions
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = local.key_administrators
    }
  }

  # The actions and conditions granted to Route 53, without kms:Verify: spec 1.2
  # decision 1, answered A on 2026-12-29 (russetleaf-docs #549)
  statement {
    sid       = "Route53DNSSECSigns"
    actions   = ["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["dnssec-route53.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_route53_zone.this.arn]
    }
  }

  # kms:CreateGrant only with kms:GrantIsForAWSResource true: spec 1.2 decision 1,
  # answered A on 2026-12-29 (russetleaf-docs #549)
  statement {
    sid       = "Route53DNSSECCreatesGrant"
    actions   = ["kms:CreateGrant"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["dnssec-route53.amazonaws.com"]
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_route53_zone.this.arn]
    }
  }
}

resource "aws_kms_key" "dnssec" {
  # checkov:skip=CKV_AWS_7:KMS does not rotate asymmetric keys; the key-signing key is rotated by adding a new one (Route 53's KSK rotation)
  region                   = "us-east-1"
  description              = "DNSSEC signing of ${var.domain_name} (rl-${var.scope})"
  customer_master_key_spec = "ECC_NIST_P256"
  key_usage                = "SIGN_VERIFY"
  deletion_window_in_days  = 30
  policy                   = data.aws_iam_policy_document.dnssec_key.json

  # Deleting the key while the DS record is published would make the zone fail
  # validation for every validating resolver.
  # prevent_destroy: spec 1.2 decision 1, answered A on 2026-12-29
  # (russetleaf-docs #549)
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "dnssec" {
  region        = "us-east-1"
  name          = "alias/rl-${var.scope}-dnssec"
  target_key_id = aws_kms_key.dnssec.key_id
}

resource "aws_route53_key_signing_key" "this" {
  hosted_zone_id             = aws_route53_zone.this.id
  key_management_service_arn = aws_kms_key.dnssec.arn
  # rl_aws_ksk (spec 1.2 decision 2, decided A): underscores, because Route 53
  # refuses hyphens in a key-signing key's name
  name   = var.ksk_name
  status = "ACTIVE"
}

resource "aws_route53_hosted_zone_dnssec" "this" {
  hosted_zone_id = aws_route53_key_signing_key.this.hosted_zone_id
  signing_status = "SIGNING"
}

# The DS record, from the key-signing key, in the parent zone: added only once signing
# is on, since a DS record for an unsigned zone breaks resolution
resource "cloudflare_dns_record" "ds" {
  zone_id = var.cloudflare_zone_id
  name    = var.domain_name
  type    = "DS"
  ttl     = 3600
  comment = "DNSSEC chain of trust to Route 53 (russetleaf-infra modules/cloudfront-edge)"
  data = {
    key_tag     = aws_route53_key_signing_key.this.key_tag
    algorithm   = aws_route53_key_signing_key.this.signing_algorithm_type
    digest_type = aws_route53_key_signing_key.this.digest_algorithm_type
    digest      = aws_route53_key_signing_key.this.digest_value
  }

  depends_on = [aws_route53_hosted_zone_dnssec.this]
}

resource "aws_route53_record" "site" {
  for_each = toset(["A", "AAAA"])

  zone_id = aws_route53_zone.this.zone_id
  name    = var.domain_name
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
    evaluate_target_health = false
  }
}
