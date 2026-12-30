# The Kubernetes API server's audit log, archived for a year where the on-premises
# cluster cannot change or delete it (ADR 1033; Phase 1 step 4.6 spec, decisions 4 and
# 5): a bucket in Log Archive with Object Lock in governance mode, like the
# organization trail's; written only by the IAM user rl-onprem-k8s-audit-archive in
# russetleaf-onprem (envs/onprem), under the prefix rl-onprem/, and by the Firehose role
# of the aws.russetleaf.dev demo cluster in russetleaf-aws (envs/aws's output
# eks_audit_firehose_role_arn; Phase 3 step 1.4 spec, "Audit logs"; improvement I1-185),
# under the prefix rl-aws/. The ProtectLogArchiveBuckets SCP (envs/org) covers it once
# it exists.

locals {
  k8s_audit_bucket_name = "rl-org-k8s-audit-${random_string.trail_suffix.result}"
  k8s_audit_writer      = "arn:aws:iam::${var.account_ids["onprem"]}:user/rl-onprem-cluster/rl-onprem-k8s-audit-archive"

  # modules/eks-cluster names the role rl-<site>-eks-audit-firehose; envs/aws's site is
  # aws. PENDING the operator: how the policy names this role is the pending decision
  # "the audit bucket's principal for the Firehose role" of the Phase 3 step 1.4 spec
  # (russetleaf-docs; recommendation A). Built as option A until it is answered: the
  # statements below name the account as the principal and hold it to this one role
  # with aws:PrincipalArn, because the role exists only while the demo stack runs, S3
  # refuses a bucket policy whose principal is a role that does not exist, and a policy
  # naming the role directly would stop matching once demo-down deletes it and the next
  # demo-up creates it again under a new unique ID. Option B (a standing role named
  # directly) or C (a writer in Log Archive) would replace these statements.
  k8s_audit_aws_account = "arn:aws:iam::${var.account_ids["aws"]}:root"
  k8s_audit_aws_writer  = "arn:aws:iam::${var.account_ids["aws"]}:role/rl-aws-eks-audit-firehose"
}

resource "aws_s3_bucket" "k8s_audit" {
  # checkov:skip=CKV_AWS_144:Cross-Region replication is step 2.5's copy to the Backup account
  # checkov:skip=CKV2_AWS_62:No event notifications: nothing reads new deliveries until step 7.15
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

# Each writer may only put objects under its own prefix; TLS only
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

  # Firehose's cross-account delivery: the same bucket-level and object-level actions
  # as the role's own policy (modules/eks-cluster/audit.tf), the objects under rl-aws/
  # only.
  # PENDING the operator: which S3 actions these two statements and the role's own
  # policy grant is the pending decision "the Firehose role's S3 actions" of the Phase 3
  # step 1.4 spec (russetleaf-docs #807; a credential's permissions, and a departure
  # from AWS's list of actions Firehose's cross-account delivery requires). The actions
  # below stay as built until it is answered, and change with the answer in both
  # places. The principal, above, is a separate pending decision.
  statement {
    sid       = "AwsFirehoseReadsBucket"
    actions   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketMultipartUploads"]
    resources = [aws_s3_bucket.k8s_audit.arn]
    principals {
      type        = "AWS"
      identifiers = [local.k8s_audit_aws_account]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.k8s_audit_aws_writer]
    }
  }

  statement {
    sid       = "AwsFirehosePutsAuditLog"
    actions   = ["s3:AbortMultipartUpload", "s3:PutObject"]
    resources = ["${aws_s3_bucket.k8s_audit.arn}/rl-aws/*"]
    principals {
      type        = "AWS"
      identifiers = [local.k8s_audit_aws_account]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.k8s_audit_aws_writer]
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
