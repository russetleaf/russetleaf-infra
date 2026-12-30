# PENDING the operator: step 1.2 decision 6 (a customer managed key for the database
# dumps). The key is built as the spec's recommendation, A, which follows ADR 1043;
# under B it is removed and the backup bucket uses SSE-S3. Not to be applied before the
# decision is answered.
#
# The database dumps' key, alias/rl-aws-db-backups (ADR 1043: "Database backups in
# S3: SSE-KMS with a customer-managed key and an S3 Bucket Key ... The key policy lets
# only the backup role (write), the restore and staging-data Jobs (read) and S3
# replication use it"), built as envs/onprem's backup key: the custodians administer
# it but cannot use it, and each user reaches it through S3 only, for this bucket only
# (with an S3 Bucket Key, "S3 Bucket Keys use the bucket ARN as encryption context").
# The users' roles come with later steps; step 2.5 adds replication. It outlives every
# demo, as the dumps do, so it has prevent_destroy. The DNSSEC and RDS keys are in
# modules/cloudfront-edge.

locals {
  db_backups_arn = "arn:aws:s3:::${local.bucket_names.db_backups}"

  # Administration only, for the key custodians (who they are is PENDING the
  # operator, step 1.2 decision 7): no Encrypt, Decrypt, ReEncrypt, GenerateDataKey or
  # CreateGrant, the same list as modules/cloudfront-edge's keys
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

  kms_via_s3 = [
    { test = "StringEquals", variable = "kms:ViaService", values = ["s3.us-east-1.amazonaws.com"] },
    { test = "StringEquals", variable = "kms:EncryptionContext:aws:s3:arn", values = [local.db_backups_arn] },
  ]

  # A statement for each kind of user that has been named; none until later steps
  db_backups_key_users = [
    for s in [
      { sid = "BackupWrites", actions = ["kms:GenerateDataKey", "kms:Decrypt"], principals = var.db_backup_writer_arns },
      { sid = "RestoreReads", actions = ["kms:Decrypt"], principals = var.db_backup_reader_arns },
    ] : s if length(s.principals) > 0
  ]

  db_backups_key_statements = concat(["CustodiansAdminister"], [for s in local.db_backups_key_users : s.sid])
}

data "aws_iam_policy_document" "db_backups_key" {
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

  dynamic "statement" {
    for_each = local.db_backups_key_users
    content {
      sid       = statement.value.sid
      actions   = statement.value.actions
      resources = ["*"]
      principals {
        type        = "AWS"
        identifiers = statement.value.principals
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
}

resource "aws_kms_key" "db_backups" {
  description             = "Database dumps of aws.russetleaf.dev (rl-aws)"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.db_backups_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "db_backups" {
  name          = "alias/rl-aws-db-backups"
  target_key_id = aws_kms_key.db_backups.key_id
}
