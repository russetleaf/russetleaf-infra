# The Log Archive bucket for the aws.russetleaf.dev demo VPC's VPC flow logs and Route
# 53 Resolver query logs (Phase 3 step 1.3 spec, "Logs to Log Archive"; ADR 1019): kept
# for a year with Object Lock in governance mode, like the organization trail's and the
# Kubernetes audit log's buckets, so the logs outlive the demo stack, which is destroyed
# after every demo (ADR 3006), and are there for forensics afterwards. Both kinds are
# delivered straight to S3 by the log delivery service, admitted for russetleaf-aws
# only, each under its own prefix.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

locals {
  bucket_arn = "arn:aws:s3:::${var.bucket_name}"
}

resource "aws_s3_bucket" "this" {
  # checkov:skip=CKV_AWS_144:PENDING the operator: not justified by the records; the bucket is in neither Phase 1 step 2.5's scope nor the disaster recovery plan, and the step 2.5 spec's pending decision 7 names five other buckets, not this one (PENDING P3 1.3 decision 10, the network logs' bucket's copy outside its Region (recommended: B, a copy in the Backup account in us-west-2, or the same answer as step 2.5's decision 7)). As built: no copy; used only for the demo VPC's flow and Resolver query logs; limited by Log Archive's separation from russetleaf-aws, versioning, Object Lock in governance mode and prevent_destroy (whether the ProtectLogArchiveBuckets SCP covers it is also pending, the Phase 3 step 1.3 spec's decision 3 of 10)
  # checkov:skip=CKV2_AWS_62:PENDING the operator: no decision records this bucket without event notifications or states the requirement, scope and controls (PENDING P3 1.3 decision 8 (recommended: A, no event notifications, a controlled deviation)). As built: none; used only for the demo VPC's flow and Resolver query logs; limited by the bucket policy admitting the delivery service for russetleaf-aws only, Block Public Access, Object Lock and server access logging
  # checkov:skip=CKV_AWS_145:PENDING the operator: no decision records SSE-S3 for this bucket (the Phase 1 step 4.6 spec's decision 4 covers only the Kubernetes audit bucket; PENDING P3 1.3 decision 9). As built: SSE-S3 (AES-256), so the log delivery service writes with no KMS permission; used only for the demo VPC's flow and Resolver query logs; limited by the bucket policy admitting the delivery service for russetleaf-aws only, Block Public Access and Object Lock
  bucket              = var.bucket_name
  object_lock_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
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
    id     = "network-logs-archive"
    status = "Enabled"
    filter {}

    expiration {
      days = var.retention_days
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

  depends_on = [aws_s3_bucket_versioning.this]
}

# Governance mode, matching the lifecycle rule
resource "aws_s3_bucket_object_lock_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    default_retention {
      mode = "GOVERNANCE"
      days = var.retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

resource "aws_s3_bucket_logging" "this" {
  bucket        = aws_s3_bucket.this.id
  target_bucket = var.access_logs_bucket
  target_prefix = "${var.bucket_name}/"
}

# The delivery service's permissions, from AWS's examples for a bucket in another
# account, read 2026-12-29:
# - flow logs (https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-s3-permissions.html):
#   s3:PutObject with aws:SourceAccount, s3:x-amz-acl and aws:SourceArn, under
#   "<optional_folder>/AWSLogs/aws-account-id=<account_id>/*" for Hive-compatible
#   prefixes, which modules/vpc-network turns on, and s3:GetBucketAcl;
# - Resolver query logs (https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-query-logs-choosing-target-resource.html):
#   s3:PutObject under "AWSLogs/<your_caller_account>/*" and s3:GetBucketAcl, both with
#   aws:SourceAccount, and s3:ListBucket for the caller's account. AWS does not say how
#   a prefix in the destination ARN combines with that path (step 1.3 spec, "Risks and
#   rollback"), so both paths are admitted until the first apply shows which one is
#   used, when the other is removed.
data "aws_iam_policy_document" "this" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [local.bucket_arn, "${local.bucket_arn}/*"]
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
    sid       = "FlowLogsDeliveryWrite"
    actions   = ["s3:PutObject"]
    resources = ["${local.bucket_arn}/${var.flow_log_prefix}/AWSLogs/aws-account-id=${var.source_account_id}/*"]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.source_account_id]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:logs:${var.source_region}:${var.source_account_id}:*"]
    }
  }

  statement {
    sid     = "QueryLogsDeliveryWrite"
    actions = ["s3:PutObject"]
    resources = [
      "${local.bucket_arn}/${var.query_log_prefix}/AWSLogs/${var.source_account_id}/*",
      "${local.bucket_arn}/AWSLogs/${var.source_account_id}/*",
    ]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.source_account_id]
    }
  }

  statement {
    sid       = "LogDeliveryAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [local.bucket_arn]
    principals {
      type        = "Service"
      identifiers = ["delivery.logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.source_account_id]
    }
  }

  # AWS's query-log example also lets the caller's account list the bucket, which
  # Resolver checks when the query logging configuration is created. It lists object
  # names only, and only where an IAM policy in russetleaf-aws also allows it.
  # PENDING the operator: whether to keep it (a cross-account grant), or to try the
  # first apply without it, is the Phase 3 step 1.3 spec's pending decision 2 of 10
  statement {
    sid       = "QueryLogsCallerListBucket"
    actions   = ["s3:ListBucket"]
    resources = [local.bucket_arn]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.source_account_id}:root"]
    }
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.this.json

  depends_on = [aws_s3_bucket_public_access_block.this]
}
