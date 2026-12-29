# The RDS customer-managed key, alias/rl-<scope>-rds (ADR 1043): RDS in this account
# uses it (kms:ViaService rds.<Region>.amazonaws.com), and the custodians only
# administer it. It lives in the always-on stack, not in envs/aws, because the final
# snapshots outlive each demo and can be restored only with the same key, so it has
# prevent_destroy and demo-down never schedules its deletion (Phase 3 step 1.2).
#
# It also encrypts the Valkey replication group at rest, through ElastiCache only
# (Phase 3 step 1.6 spec decision 6, decided 2026-12-29: B): the cache holds copies of
# the database's rows, so the database's key protects them too. AWS: "To use
# kms:ViaService with ElastiCache, include both ViaService names in the condition key
# value: elasticache.AWS_region.amazonaws.com and dax.AWS_region.amazonaws.com."
# (At-Rest Encryption in ElastiCache)

locals {
  rds_via_service = "rds.${data.aws_region.current.region}.amazonaws.com"
  elasticache_via_services = [
    "elasticache.${data.aws_region.current.region}.amazonaws.com",
    "dax.${data.aws_region.current.region}.amazonaws.com",
  ]
}

data "aws_iam_policy_document" "rds_key" {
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

  # Use only through RDS, by identities of this account that IAM also allows
  statement {
    sid = "RDSUses"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.rds_via_service]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [local.account_id]
    }
  }

  statement {
    sid       = "RDSCreatesGrants"
    actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.rds_via_service]
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }

  # Use only through ElastiCache, by identities of this account that IAM also allows
  statement {
    sid = "ElastiCacheUses"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = local.elasticache_via_services
    }
    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [local.account_id]
    }
  }

  # ElastiCache holds one grant per cache for its lifetime, and one per backup
  statement {
    sid       = "ElastiCacheCreatesGrants"
    actions   = ["kms:CreateGrant", "kms:ListGrants", "kms:RevokeGrant"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = local.elasticache_via_services
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

resource "aws_kms_key" "rds" {
  description             = "RDS for MariaDB storage and snapshots, and ElastiCache Valkey at rest (rl-${var.scope})"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.rds_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "rds" {
  name          = "alias/rl-${var.scope}-rds"
  target_key_id = aws_kms_key.rds.key_id
}
