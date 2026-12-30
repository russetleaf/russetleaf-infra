# The organization trail (Phase 1 step 2.1b spec, decisions 1-3 and 10): its bucket in
# Log Archive with Object Lock, its KMS key in Security Tooling, the access-log bucket
# that receives the trail bucket's server access logs (CIS CloudTrail.7), and the trail,
# created from Security Tooling as CloudTrail's delegated administrator and owned by the
# management account ("The organization's management account remains the owner of any
# CloudTrail organization resources the delegated administrator creates").

# Only the ID is used, so the provider skips the account and root lookups
data "aws_organizations_organization" "this" {
  provider = aws.security

  return_organization_only = true
}

locals {
  mgmt_id               = var.account_ids["mgmt"]
  org_id                = data.aws_organizations_organization.this.id
  trail_name            = "rl-org-trail"
  trail_arn             = "arn:aws:cloudtrail:us-east-1:${local.mgmt_id}:trail/${local.trail_name}"
  trail_bucket_name     = "rl-org-cloudtrail-${random_string.trail_suffix.result}"
  trail_bucket_arn      = "arn:aws:s3:::${local.trail_bucket_name}"
  access_log_bucket     = "rl-org-s3-access-logs-${random_string.trail_suffix.result}"
  access_log_bucket_arn = "arn:aws:s3:::${local.access_log_bucket}"
  state_bucket_name     = "rl-org-opentofu-state-967fm1k3"

  # russetleaf-onprem's buckets (envs/onprem, step 2.3), by name: their suffix is fixed
  # once created, and names are not secret
  onprem_bucket_suffix = "9qod2kqx"
  onprem_db_backups    = "rl-onprem-db-backups-${local.onprem_bucket_suffix}"

  # Object Lock's default retention is switched on in its own apply, once the first
  # logs have arrived and validate (spec, "Risks and rollback")
  trail_object_lock_retention = true
}

resource "random_string" "trail_suffix" {
  length  = 8
  upper   = false
  special = false
}

# --- The trail's key, in Security Tooling (decision 3) ---

data "aws_iam_policy_document" "trail_key" {
  provider = aws.security
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also lets the operator's sessions in Security Tooling read the logs; used only for alias/rl-org-cloudtrail, the organization trail's key (step 2.1b spec, decision 3); limited by CloudTrail's service principal to this trail only (aws:SourceArn, and the management account's trails in the encryption context), IAM in Security Tooling, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also lets the operator's sessions in Security Tooling read the logs; used only for alias/rl-org-cloudtrail, the organization trail's key (step 2.1b spec, decision 3); limited by CloudTrail's service principal to this trail only (aws:SourceArn, and the management account's trails in the encryption context), IAM in Security Tooling, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also lets the operator's sessions in Security Tooling read the logs; used only for alias/rl-org-cloudtrail, the organization trail's key (step 2.1b spec, decision 3); limited by CloudTrail's service principal to this trail only (aws:SourceArn, and the management account's trails in the encryption context), IAM in Security Tooling, yearly rotation and a 30-day deletion window, and prevent_destroy
  statement {
    sid       = "AccountRoot"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.account_ids["security"]}:root"]
    }
  }

  # AWS's CloudTrail key policy: encrypt for this trail only, whose ARN carries the
  # management account's ID
  statement {
    sid       = "CloudTrailEncrypt"
    actions   = ["kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:aws:cloudtrail:*:${local.mgmt_id}:trail/*"]
    }
  }

  statement {
    sid       = "CloudTrailDescribe"
    actions   = ["kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  # "If you are using an existing S3 bucket with an S3 Bucket Key, kms:Decrypt
  # permissions are required to create or update a trail with SSE-KMS encryption
  # enabled": AWS's page does not say for which principal, so CloudTrail's service
  # principal gets it here, scoped to this trail, and the operator's sessions in
  # Security Tooling through AccountRoot (which also covers reading the logs)
  statement {
    sid       = "CloudTrailDecrypt"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
}

resource "aws_kms_key" "trail" {
  provider = aws.security

  description             = "Organization trail logs"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.trail_key.json

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "trail" {
  provider = aws.security

  name          = "alias/rl-org-cloudtrail"
  target_key_id = aws_kms_key.trail.key_id
}

# --- The trail's bucket, in Log Archive (decision 1) ---

resource "aws_s3_bucket" "trail" {
  # checkov:skip=CKV_AWS_144:Requirement: the disaster recovery plan holds the organization trail's logs as already isolated, in Log Archive, separate from every workload account, under Object Lock, with a us-west-2 copy optional (disaster recovery plan; ADR 1018, Update of 2026-11-01), so step 2.5 does not copy them; used only for rl-org-cloudtrail-<suffix>; limited by Object Lock (governance mode, 365 days), log file validation, the ProtectLogArchiveBuckets SCP and SSE-KMS under alias/rl-org-cloudtrail
  # checkov:skip=CKV2_AWS_62:PENDING the operator (brief 290): Phase 1 step 7.15 decision 1 (A) covers only CloudTrail management events and GuardDuty findings forwarded through EventBridge and Firehose, not object events on this bucket, and no decision records this bucket without event notifications or states the requirement, scope and controls. As built: none; used only for rl-org-cloudtrail-<suffix>; limited by the bucket policy admitting CloudTrail writes for the organization trail only, Block Public Access, SSE-KMS, Object Lock in governance mode, server access logging and the ProtectLogArchiveBuckets SCP
  provider = aws.logs

  bucket              = local.trail_bucket_name
  object_lock_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "trail" {
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "trail" {
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.trail.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "trail" {
  provider = aws.logs

  bucket                  = aws_s3_bucket.trail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "trail" {
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "trail" {
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id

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

  depends_on = [aws_s3_bucket_versioning.trail]
}

# Governance mode, 365 days, matching the lifecycle rule (decision 1)
resource "aws_s3_bucket_object_lock_configuration" "trail" {
  count    = local.trail_object_lock_retention ? 1 : 0
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id
  rule {
    default_retention {
      mode = "GOVERNANCE"
      days = 365
    }
  }

  depends_on = [aws_s3_bucket_versioning.trail]
}

resource "aws_s3_bucket_logging" "trail" {
  provider = aws.logs

  bucket        = aws_s3_bucket.trail.id
  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "${local.trail_bucket_name}/"
}

# AWS's bucket policy for an organization trail: both delivery prefixes, each
# conditioned on the trail's ARN; Security Tooling reads the logs; TLS only
data "aws_iam_policy_document" "trail_bucket" {
  provider = aws.logs

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.trail_bucket_arn, "${local.trail_bucket_arn}/*"]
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
    sid       = "AWSCloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [local.trail_bucket_arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid     = "AWSCloudTrailWrite"
    actions = ["s3:PutObject"]
    resources = [
      "${local.trail_bucket_arn}/AWSLogs/${local.mgmt_id}/*",
      "${local.trail_bucket_arn}/AWSLogs/${local.org_id}/*",
    ]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "SecurityToolingReads"
    actions   = ["s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket"]
    resources = [local.trail_bucket_arn, "${local.trail_bucket_arn}/*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.account_ids["security"]}:root"]
    }
  }
}

resource "aws_s3_bucket_policy" "trail" {
  provider = aws.logs

  bucket = aws_s3_bucket.trail.id
  policy = data.aws_iam_policy_document.trail_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.trail]
}

# --- The access-log bucket, in Log Archive (decision 10) ---

resource "aws_s3_bucket" "access_logs" {
  # checkov:skip=CKV_AWS_144:Not justified by the records: the bucket is in neither step 2.5's scope nor the disaster recovery plan, pending the operator (step 2.5 spec, pending decision of 2026-12-29 on the buckets the disaster recovery plan does not list); used only for rl-org-s3-access-logs-<suffix>; limited by Log Archive's separation from every workload account, the ProtectLogArchiveBuckets SCP
  # checkov:skip=CKV2_AWS_62:PENDING the operator: no decision records this bucket without S3 event notifications (see brief 290 for the trail bucket and step 4.6 decision 12). As built: none; used only for rl-org-s3-access-logs-<suffix>; limited by the ProtectLogArchiveBuckets SCP, which also keeps access logging from being changed
  # checkov:skip=CKV_AWS_18:Requirement: AWS says the target logging bucket does not need server access logging and that its findings should be suppressed (Security Hub CSPM S3.9; step 2.1b spec, decision 12); used only for rl-org-s3-access-logs-<suffix> itself; limited by CloudTrail's management events on the bucket and the ProtectLogArchiveBuckets SCP
  # checkov:skip=CKV_AWS_145:Requirement: server access logs can be delivered only to a bucket with SSE-S3 (step 2.1b spec, decision 10; cryptography inventory); used only for rl-org-s3-access-logs-<suffix>; limited by SSE-S3 (AES-256), Block Public Access, the bucket policy and the ProtectLogArchiveBuckets SCP
  provider = aws.logs

  bucket = local.access_log_bucket

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "access_logs" {
  provider = aws.logs

  bucket = aws_s3_bucket.access_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "access_logs" {
  provider = aws.logs

  bucket = aws_s3_bucket.access_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "access_logs" {
  provider = aws.logs

  bucket                  = aws_s3_bucket.access_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "access_logs" {
  provider = aws.logs

  bucket = aws_s3_bucket.access_logs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "access_logs" {
  provider = aws.logs

  bucket = aws_s3_bucket.access_logs.id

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

  depends_on = [aws_s3_bucket_versioning.access_logs]
}

# The logging service principal writes, for the trail and Config buckets only; TLS only
data "aws_iam_policy_document" "access_logs" {
  provider = aws.logs

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.access_log_bucket_arn, "${local.access_log_bucket_arn}/*"]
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
    sid     = "S3ServerAccessLogsPolicy"
    actions = ["s3:PutObject"]
    resources = [
      "${local.access_log_bucket_arn}/${local.trail_bucket_name}/*",
      "${local.access_log_bucket_arn}/${local.config_bucket_name}/*",
    ]
    principals {
      type        = "Service"
      identifiers = ["logging.s3.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [local.trail_bucket_arn, local.config_bucket_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_ids["logs"]]
    }
  }
}

resource "aws_s3_bucket_policy" "access_logs" {
  provider = aws.logs

  bucket = aws_s3_bucket.access_logs.id
  policy = data.aws_iam_policy_document.access_logs.json

  depends_on = [aws_s3_bucket_public_access_block.access_logs]
}

# --- The trail (decision 2) ---

resource "aws_cloudtrail" "org" {
  # checkov:skip=CKV_AWS_252:Requirement: no step consumes a notification per log file, since the alerts come from EventBridge rules on CloudTrail events (step 2.1b spec, decision 8); used only for the organization trail; limited by those EventBridge rules, log file validation and Log Archive's Object Lock
  # checkov:skip=CKV2_AWS_10:Requirement: CloudTrail.5 is turned off, so the trail is not sent to CloudWatch Logs: the sign-in alerts use EventBridge, and step 7.15 forwards the logs to Loki's security tenant (step 2.1b spec, decision 12); used only for the organization trail; limited by the EventBridge alert rules, log file validation and Log Archive's Object Lock
  provider = aws.security

  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.trail.id
  kms_key_id                    = aws_kms_key.trail.arn
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true

  advanced_event_selector {
    name = "Management events"
    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }

  # S3 data events for the state bucket and the database backups (step 2.3 spec, decision
  # 5); the Backup account's buckets join in step 2.5
  advanced_event_selector {
    name = "State and backup bucket data events"
    field_selector {
      field  = "eventCategory"
      equals = ["Data"]
    }
    field_selector {
      field  = "resources.type"
      equals = ["AWS::S3::Object"]
    }
    field_selector {
      field       = "resources.ARN"
      starts_with = ["arn:aws:s3:::${local.state_bucket_name}/", "arn:aws:s3:::${local.onprem_db_backups}/"]
    }
  }

  # The provider's page still says an organization trail must be created in the
  # management account; AWS's CreateTrail allows "the management account or delegated
  # administrator account for an organization", and the provider passes the flag on
  # Known provider bug (hashicorp/terraform-provider-aws#51505, open): the read right
  # after the create runs before CloudTrail's copy of the trail exists in the management
  # account, fails with InvalidTrailNameException, and leaves the trail tainted though
  # it is logging. A rebuild runs `tofu untaint aws_cloudtrail.org` after that first
  # apply; later reads and plans work (step 2.1b, 2026-12-21)
  depends_on = [
    aws_s3_bucket_policy.trail,
    aws_s3_bucket_server_side_encryption_configuration.trail,
    aws_kms_alias.trail,
  ]
}
