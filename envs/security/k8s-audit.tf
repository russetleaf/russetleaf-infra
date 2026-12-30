# The Kubernetes API server's audit log, archived for a year where the on-premises
# cluster cannot change or delete it (ADR 1033; Phase 1 step 4.6 spec, decisions 4 and
# 5): a bucket in Log Archive with Object Lock in governance mode, like the
# organization trail's; written only by the IAM user rl-onprem-k8s-audit-archive in
# russetleaf-onprem (envs/onprem), under the prefix rl-onprem/, so Phase 3's EKS audit
# logs can share the bucket under their own prefix. The ProtectLogArchiveBuckets SCP
# (envs/org) covers it once it exists.

locals {
  k8s_audit_bucket_name = "rl-org-k8s-audit-${random_string.trail_suffix.result}"
  k8s_audit_writer      = "arn:aws:iam::${var.account_ids["onprem"]}:user/rl-onprem-cluster/rl-onprem-k8s-audit-archive"
}

resource "aws_s3_bucket" "k8s_audit" {
  # checkov:skip=CKV_AWS_144:Cross-Region replication is step 2.5's copy to the Backup account
  # checkov:skip=CKV2_AWS_62:PENDING the operator (4.6, decision 12): Phase 1 step 7.15 decision 1 (A) covers only CloudTrail management events and GuardDuty findings, and the cluster's audit events reach Loki through Alloy on the control-plane hosts (step 4.6), not from this archive; no decision records whether the archive needs object events (for example to detect a missing or unexpected upload) beyond the alert on each upload's exit code (step 4.6 spec, decision 4). As built: none; used only for the on-premises cluster's Kubernetes API server audit log; limited by the bucket policy admitting only rl-onprem-k8s-audit-archive's PutObject under rl-onprem/, Block Public Access, Object Lock in governance mode, server access logging and the ProtectLogArchiveBuckets SCP
  # checkov:skip=CKV_AWS_145:SSE-S3, so the cross-account writer needs no KMS permission (step 4.6 spec)
  provider = aws.logs

  bucket              = local.k8s_audit_bucket_name
  object_lock_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "k8s_audit" {
  provider = aws.logs

  bucket                  = aws_s3_bucket.k8s_audit.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id

  rule {
    id     = "k8s-audit-archive"
    status = "Enabled"
    filter {}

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

  depends_on = [aws_s3_bucket_versioning.k8s_audit]
}

# Governance mode, 365 days, matching the lifecycle rule (decision 5)
resource "aws_s3_bucket_object_lock_configuration" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id
  rule {
    default_retention {
      mode = "GOVERNANCE"
      days = 365
    }
  }

  depends_on = [aws_s3_bucket_versioning.k8s_audit]
}

resource "aws_s3_bucket_logging" "k8s_audit" {
  provider = aws.logs

  bucket        = aws_s3_bucket.k8s_audit.id
  target_bucket = aws_s3_bucket.access_logs.id
  target_prefix = "${local.k8s_audit_bucket_name}/"
}

# The writer may only put objects under its prefix; TLS only
data "aws_iam_policy_document" "k8s_audit_bucket" {
  provider = aws.logs

  statement {
    sid       = "OnpremWriterPutsAuditLog"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.k8s_audit.arn}/rl-onprem/*"]
    principals {
      type        = "AWS"
      identifiers = [local.k8s_audit_writer]
    }
  }

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.k8s_audit.arn, "${aws_s3_bucket.k8s_audit.arn}/*"]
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
}

resource "aws_s3_bucket_policy" "k8s_audit" {
  provider = aws.logs

  bucket = aws_s3_bucket.k8s_audit.id
  policy = data.aws_iam_policy_document.k8s_audit_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.k8s_audit]
}
