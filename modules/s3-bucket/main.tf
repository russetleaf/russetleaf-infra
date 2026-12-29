# A private S3 bucket as every russetleaf bucket is built (ADR 1042; Phase 1 step 2.3
# spec): Block Public Access, bucket-owner-enforced ownership, TLS only, incomplete
# multipart uploads aborted after 7 days, and prevent_destroy, so no plan can delete
# it without a deliberate code change (design, "Rollback strategy").

locals {
  arn = "arn:aws:s3:::${var.name}"
}

resource "aws_s3_bucket" "this" {
  # checkov:skip=CKV_AWS_144:Requirement: the disaster recovery plan copies only the media and database backup buckets, by step 2.5's replication to the Backup account (not yet built), and keeps no copy of the log and trace buckets (short-lived operational data), so the module does not replicate by itself; used only for the buckets built with this module, until step 2.5 adds replication to the two that need it; limited by versioning where set, prevent_destroy, Block Public Access and TLS only; the access-log and staging media buckets are in no record, pending the operator (step 2.5 spec, pending decision of 2026-12-29 on the buckets the disaster recovery plan does not list)
  # checkov:skip=CKV2_AWS_62:Requirement: no step consumes object events from these buckets; step 2.5 adds replication failure events on the replicated buckets (disaster recovery plan, watching the copies); used only for the buckets built with this module; limited by CloudTrail's management events and the server access logs of the buckets that set access_log_bucket
  bucket = var.name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "this" {
  count = var.versioned ? 1 : 0

  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.kms_key_arn == null ? "AES256" : "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = var.kms_key_arn != null
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "lifecycle"
    status = "Enabled"
    filter {}

    dynamic "expiration" {
      for_each = var.expiration_days == null ? [] : [var.expiration_days]
      content {
        days = expiration.value
      }
    }

    dynamic "noncurrent_version_expiration" {
      for_each = var.noncurrent_expiration_days == null ? [] : [var.noncurrent_expiration_days]
      content {
        noncurrent_days = noncurrent_version_expiration.value
      }
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # In a versioned bucket, expiring the current version only adds a delete marker;
  # this removes the markers once no version is left behind them (ADR 1042's update)
  dynamic "rule" {
    for_each = var.versioned && var.expiration_days != null ? [1] : []
    content {
      id     = "expired-delete-markers"
      status = "Enabled"
      filter {}

      expiration {
        expired_object_delete_marker = true
      }

      abort_incomplete_multipart_upload {
        days_after_initiation = 7
      }
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

resource "aws_s3_bucket_logging" "this" {
  count = var.access_logging ? 1 : 0

  bucket        = aws_s3_bucket.this.id
  target_bucket = var.access_log_bucket
  target_prefix = "${var.name}/"
}

data "aws_iam_policy_document" "this" {
  source_policy_documents = var.policy_documents

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.arn, "${local.arn}/*"]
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

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.this.json

  depends_on = [aws_s3_bucket_public_access_block.this]
}
