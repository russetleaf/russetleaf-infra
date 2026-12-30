# The demo stack's secrets key, alias/rl-aws-secrets (Phase 3 step 1.6 spec, decision
# 7, decided 2026-12-29: B). It encrypts every Secrets Manager entry of the demo stack
# (envs/aws): the wordpress user's secret and the Valkey AUTH token
# (modules/rds-mariadb, modules/elasticache-valkey), the master user's secret that RDS
# manages (master_user_secret_kms_key_id), and step 1.7's hand-set entries
# (modules/app-permissions). The master secret opens the whole database, so it gets a
# key policy the project controls, as ADR 1043 gives the database and its backups.
# AWS: "You might want to use different KMS keys to set custom permissions on the keys
# for a group of secrets" (Secret encryption and decryption in AWS Secrets Manager).
#
# - The custodians administer it but never use it, as the other keys here.
# - The writers (the demo apply role, and any extra role named, such as the
#   operator's administrative role that sets the hand-set values) create and write
#   secrets through Secrets Manager, and let RDS take the grant it needs for the
#   master secret ("the user who specifies the customer managed key to encrypt the
#   secret in Secrets Manager must have permissions to perform the following
#   operations: kms:Decrypt, kms:GenerateDataKey, kms:CreateGrant", Password
#   management with Amazon RDS and AWS Secrets Manager).
# - The readers (External Secrets, the RDS Proxy and the db-setup Job) only decrypt,
#   and only through Secrets Manager.
#
# The writers and readers are demo-stack roles, created and destroyed with each demo,
# so the policy names them by aws:PrincipalArn on the account principal rather than
# as principals: a key policy cannot name a role that does not exist, and a deleted
# role named as a principal would turn into an ID that no new role matches. It
# outlives every demo, as the edge's other keys do, so it has prevent_destroy.

locals {
  secrets_via_service = "secretsmanager.us-east-1.amazonaws.com"

  secrets_key_reader_arns = [for name in var.secrets_key_reader_role_names : "arn:aws:iam::${var.aws_account_id}:role/${name}"]
  secrets_key_writer_arns = concat(
    [for name in var.secrets_key_writer_role_names : "arn:aws:iam::${var.aws_account_id}:role/${name}"],
    var.secrets_key_extra_writer_arns,
  )

  secrets_key_statements = ["CustodiansAdminister", "WritersThroughSecretsManager", "WritersGrantToRDS", "ReadersThroughSecretsManager"]
}

data "aws_iam_policy_document" "secrets_key" {
  # checkov:skip=CKV_AWS_109:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_111:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_356:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  statement {
    sid       = "CustodiansAdminister"
    actions   = local.key_admin_actions
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.key_administrator_arns
    }
  }

  # Create and write secrets: GenerateDataKey for each new value, Decrypt for the
  # validation call Secrets Manager makes when a key is set and for idempotent writes
  statement {
    sid       = "WritersThroughSecretsManager"
    actions   = ["kms:Decrypt", "kms:DescribeKey", "kms:GenerateDataKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.aws_account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.secrets_via_service, "rds.us-east-1.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [var.aws_account_id]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.secrets_key_writer_arns
    }
  }

  # RDS manages and rotates the master secret with a grant taken when the instance is
  # created; only for an AWS resource
  statement {
    sid       = "WritersGrantToRDS"
    actions   = ["kms:CreateGrant"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.aws_account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.secrets_via_service, "rds.us-east-1.amazonaws.com"]
    }
    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.secrets_key_writer_arns
    }
  }

  # Read only: Decrypt, through Secrets Manager (GetSecretValue), nothing else
  statement {
    sid       = "ReadersThroughSecretsManager"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.aws_account_id}:root"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.secrets_via_service]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [var.aws_account_id]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.secrets_key_reader_arns
    }
  }
}

resource "aws_kms_key" "secrets" {
  description             = "Secrets Manager entries of the aws.russetleaf.dev demo stack (rl-aws)"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.secrets_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/rl-aws-secrets"
  target_key_id = aws_kms_key.secrets.key_id
}
