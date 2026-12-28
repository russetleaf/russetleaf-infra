# The database backups' key (ADR 1043; Phase 1 step 2.3 spec, decision 11): the
# account may administer it but not use it, so the operator's admin session cannot
# decrypt a backup; only the backup user (GenerateDataKey and Decrypt, which "a
# multipart upload" needs) and the restore user (Decrypt; staging's restore uses its key
# too, step 5.6's decision 3A) use it, through S3 only. Step 2.5 adds replication. With an S3 Bucket Key, "S3 Bucket Keys use the
# bucket ARN as encryption context".

locals {
  db_backups_arn = "arn:aws:s3:::${local.bucket_names.db_backups}"

  kms_via_s3 = [
    { test = "StringEquals", variable = "kms:ViaService", values = ["s3.us-east-1.amazonaws.com"] },
    { test = "StringEquals", variable = "kms:EncryptionContext:aws:s3:arn", values = [local.db_backups_arn] },
  ]
}

data "aws_iam_policy_document" "db_backups_key" {
  # checkov:skip=CKV_AWS_109:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_111:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_356:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # Administration only: no Encrypt, Decrypt, ReEncrypt, GenerateDataKey or CreateGrant
  statement {
    sid = "AccountAdministers"
    actions = [
      "kms:CancelKeyDeletion",
      "kms:DeleteAlias",
      "kms:DescribeKey",
      "kms:DisableKey",
      "kms:DisableKeyRotation",
      "kms:EnableKey",
      "kms:EnableKeyRotation",
      "kms:GetKeyPolicy",
      "kms:GetKeyRotationStatus",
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
      "kms:CreateAlias",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.aws_account_id}:root"]
    }
  }

  statement {
    sid       = "BackupWrites"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_user.cluster["db-backup"].arn]
    }
    dynamic "condition" {
      for_each = local.kms_via_s3
      content {
        test     = condition.value.test
        variable = condition.value.variable
        values   = condition.value.values
      }
    }
  }

  # The restore user only: staging restores with its key too (step 5.6, decision 3A), so
  # the staging user, which staging WordPress's pods hold, no longer decrypts backups
  statement {
    sid       = "RestoreRead"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_user.cluster["db-restore"].arn]
    }
    dynamic "condition" {
      for_each = local.kms_via_s3
      content {
        test     = condition.value.test
        variable = condition.value.variable
        values   = condition.value.values
      }
    }
  }
}

resource "aws_kms_key" "db_backups" {
  description             = "Database backups (rl-onprem)"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.db_backups_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "db_backups" {
  name          = "alias/rl-onprem-db-backups"
  target_key_id = aws_kms_key.db_backups.key_id
}
