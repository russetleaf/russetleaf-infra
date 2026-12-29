# AWS Config (Phase 1 step 2.1b spec): Log Archive's Config bucket and its key, and a
# recorder in every account and both Regions (modules/config-recorder). The aggregator
# and the conformance pack in Security Tooling follow in their own change.

locals {
  # The accounts that record, with their providers wired below; their IDs for the
  # bucket and key policies' aws:SourceAccount conditions
  recording_accounts = ["mgmt", "security", "logs", "shared", "onprem", "backup", "policytest"]
  recording_ids      = [for code in local.recording_accounts : var.account_ids[code]]
  config_bucket_name = "rl-org-config-${random_string.config_suffix.result}"
  config_bucket_arn  = "arn:aws:s3:::${local.config_bucket_name}"
}

resource "random_string" "config_suffix" {
  length  = 8
  upper   = false
  special = false
}

# --- The bucket's key, in Log Archive (spec, decision 3: "The Config key stays in Log
# Archive") ---

data "aws_iam_policy_document" "config_key" {
  provider = aws.logs
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-config, the key of Config's deliveries in Log Archive (step 2.1b spec, decision 3); limited by Config's service principal to Decrypt and GenerateDataKey for the seven recording accounts only (aws:SourceAccount), IAM in Log Archive, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-config, the key of Config's deliveries in Log Archive (step 2.1b spec, decision 3); limited by Config's service principal to Decrypt and GenerateDataKey for the seven recording accounts only (aws:SourceAccount), IAM in Log Archive, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-config, the key of Config's deliveries in Log Archive (step 2.1b spec, decision 3); limited by Config's service principal to Decrypt and GenerateDataKey for the seven recording accounts only (aws:SourceAccount), IAM in Log Archive, yearly rotation and a 30-day deletion window, and prevent_destroy
  statement {
    sid       = "AccountRoot"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.account_ids["logs"]}:root"]
    }
  }

  # Config's service-linked role in each account writes through the service principal
  statement {
    sid       = "ConfigDelivery"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = local.recording_ids
    }
  }
}

resource "aws_kms_key" "config" {
  provider = aws.logs

  description             = "AWS Config delivery bucket"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.config_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "config" {
  provider = aws.logs

  name          = "alias/rl-org-config"
  target_key_id = aws_kms_key.config.key_id
}

# --- The bucket ---

resource "aws_s3_bucket" "config" {
  # checkov:skip=CKV_AWS_144:Not justified by the records: the bucket is in neither step 2.5's scope nor the disaster recovery plan, pending the operator (step 2.5 spec, pending decision of 2026-12-29 on the buckets the disaster recovery plan does not list); used only for rl-org-config-<suffix>; limited by Log Archive's separation from every workload account, versioning and the ProtectLogArchiveBuckets SCP, and SSE-KMS under alias/rl-org-config
  # checkov:skip=CKV2_AWS_62:Requirement: no step consumes Config's deliveries as they arrive: findings come from Config and Security Hub CSPM (step 2.1b spec), and step 7.15 forwards security events through EventBridge and Firehose, not bucket notifications (step 7.15 spec, decision 1); used only for rl-org-config-<suffix>; limited by its server access logs, the ProtectLogArchiveBuckets SCP and SSE-KMS under alias/rl-org-config
  provider = aws.logs

  bucket = local.config_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "config" {
  provider = aws.logs

  bucket = aws_s3_bucket.config.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "config" {
  provider = aws.logs

  bucket = aws_s3_bucket.config.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.config.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "config" {
  provider = aws.logs

  bucket                  = aws_s3_bucket.config.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "config" {
  provider = aws.logs

  bucket = aws_s3_bucket.config.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# ADR 1042's rules for Log Archive (spec, "Log Archive buckets"): Glacier Instant
# Retrieval after 30 days, the current version expired after a year, a noncurrent one
# deleted a day later, expired delete markers removed, multipart uploads aborted
resource "aws_s3_bucket_lifecycle_configuration" "config" {
  provider = aws.logs

  bucket = aws_s3_bucket.config.id

  rule {
    id     = "log-archive"
    status = "Enabled"
    filter {}

    transition {
      days          = 30
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = 365
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  rule {
    id     = "expired-delete-markers"
    status = "Enabled"
    filter {}

    expiration {
      expired_object_delete_marker = true
    }
  }

  depends_on = [aws_s3_bucket_versioning.config]
}

# AWS Config's bucket policy for its service-linked role, one delivery prefix per
# account, and TLS only
data "aws_iam_policy_document" "config_bucket" {
  provider = aws.logs

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.config_bucket_arn, "${local.config_bucket_arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "AWSConfigBucketPermissionsCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [local.config_bucket_arn]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = local.recording_ids
    }
  }

  statement {
    sid       = "AWSConfigBucketExistenceCheck"
    actions   = ["s3:ListBucket"]
    resources = [local.config_bucket_arn]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = local.recording_ids
    }
  }

  statement {
    sid       = "AWSConfigBucketDelivery"
    actions   = ["s3:PutObject"]
    resources = [for id in local.recording_ids : "${local.config_bucket_arn}/AWSLogs/${id}/Config/*"]
    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = local.recording_ids
    }
  }
}

resource "aws_s3_bucket_policy" "config" {
  provider = aws.logs

  bucket = aws_s3_bucket.config.id
  policy = data.aws_iam_policy_document.config_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.config]
}

# --- The recorders ---

module "config_mgmt" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.mgmt }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_security" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.security }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_logs" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.logs }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_shared" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.shared }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_onprem" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.onprem }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_backup" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.backup }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

module "config_policytest" {
  source    = "./modules/config-recorder"
  providers = { aws = aws.policytest }

  regions     = local.regions
  bucket_name = aws_s3_bucket.config.bucket
  kms_key_arn = aws_kms_key.config.arn

  depends_on = [aws_s3_bucket_policy.config]
}

# S3.9 for the Config bucket: its server access logs go to the access-log bucket
# (cloudtrail.tf), which allows this source in its bucket policy
resource "aws_s3_bucket_logging" "config" {
  provider = aws.logs

  bucket        = aws_s3_bucket.config.id
  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "${local.config_bucket_name}/"
}
