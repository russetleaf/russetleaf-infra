# The OpenTofu state bucket in russetleaf-shared-services (Phase 1 step 2.1 spec,
# "The bucket"; ADR 1042): one key per root module, envs/<name>/terraform.tfstate,
# with native locking (use_lockfile). Each CI role's access is granted in three
# places, as cross-account access requires: this bucket policy, the key policy, and
# the role's own IAM policy (modules/github-roles). With an S3 Bucket Key the
# encryption context is the bucket's ARN, so isolation between environments rests
# on the bucket policy, which also denies each role every other environment's keys.

resource "random_string" "state_suffix" {
  length  = 8
  upper   = false
  special = false
}

data "aws_caller_identity" "shared" {
  provider = aws.shared
}

locals {
  # Built from the suffix, which is applied first, so the bucket policy and the
  # roles' state policies are known at plan time for Access Analyzer
  state_bucket_name = "rl-org-opentofu-state-${random_string.state_suffix.result}"
  state_bucket_arn  = "arn:aws:s3:::${local.state_bucket_name}"
  shared_root       = "arn:aws:iam::${data.aws_caller_identity.shared.account_id}:root"
  # Identity Center's roles; no Region segment, as the identity source is in us-east-1
  sso_role_arn = "arn:aws:iam::${data.aws_caller_identity.shared.account_id}:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO"
}

# --- The bucket's key ---

data "aws_iam_policy_document" "state_key" {
  provider = aws.shared
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-opentofu-state, the state bucket's key (step 2.1 spec, decision 1); limited by the CI roles' use only through S3 in us-east-1 (kms:ViaService), IAM in russetleaf-shared-services, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-opentofu-state, the state bucket's key (step 2.1 spec, decision 1); limited by the CI roles' use only through S3 in us-east-1 (kms:ViaService), IAM in russetleaf-shared-services, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-opentofu-state, the state bucket's key (step 2.1 spec, decision 1); limited by the CI roles' use only through S3 in us-east-1 (kms:ViaService), IAM in russetleaf-shared-services, yearly rotation and a 30-day deletion window, and prevent_destroy
  statement {
    sid       = "AccountRoot"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.shared_root]
    }
  }

  statement {
    sid       = "CiRolesThroughS3"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = local.state_role_list
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.us-east-1.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "state" {
  provider = aws.shared

  description             = "OpenTofu state bucket"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.state_key.json

  depends_on = [module.roles_shared]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "state" {
  provider = aws.shared

  name          = "alias/rl-org-opentofu-state"
  target_key_id = aws_kms_key.state.key_id
}

# --- The bucket ---

resource "aws_s3_bucket" "state" {
  # checkov:skip=CKV_AWS_144:Requirement: replication to the Backup account's Object Lock bucket in us-west-2 is step 2.5's work, not yet built (step 2.1 spec, Out of scope; disaster recovery plan); used only for the state bucket, until step 2.5's replication rule ends it; limited by versioning with old versions kept 90 days, prevent_destroy, and the state's own encryption by OpenTofu (ADR 1054)
  # checkov:skip=CKV_AWS_18:Requirement: a bucket's server access logs can go only to a bucket in its own account and Region, and the organization trail already records every object read and write of this bucket as S3 data events (step 2.1b spec, decision 12: S3.9 suppressed for the state bucket); used only for the state bucket; limited by those data events, delivered to Log Archive under Object Lock
  # checkov:skip=CKV2_AWS_62:PENDING the operator (step 7.15 spec, decision 11): no decision records this bucket without S3 event notifications (that decision is for the trail bucket; see also step 4.6 decision 12). As built: none; used only for the state bucket; limited by those data events and versioning
  provider = aws.shared

  bucket = local.state_bucket_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "state" {
  provider = aws.shared

  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  provider = aws.shared

  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  provider = aws.shared

  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  provider = aws.shared

  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  provider = aws.shared

  bucket = aws_s3_bucket.state.id

  rule {
    id     = "old-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    # Each deleted .tflock leaves a delete marker; remove them once nothing is under them
    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.state]
}

# --- The bucket policy ---

locals {
  # Each plan and apply role's own state and lock objects, by role (onprem-plan, ...)
  role_state_objects = {
    for name, r in local.state_roles : name => {
      arn = r.arn
      objects = flatten([for key in local.state_keys[r.code] : [
        "${local.state_bucket_arn}/${key}",
        "${local.state_bucket_arn}/${key}.tflock", # use_lockfile (OpenTofu's lockFileSuffix)
      ]])
    }
  }
}

data "aws_iam_policy_document" "state_bucket" {
  provider = aws.shared
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      local.state_bucket_arn,
      "${local.state_bucket_arn}/*",
    ]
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
    sid       = "CiRolesList"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]
    principals {
      type        = "AWS"
      identifiers = local.state_role_list
    }
  }

  dynamic "statement" {
    for_each = local.role_state_objects
    content {
      sid       = "OwnState${replace(title(replace(statement.key, "-", " ")), " ", "")}"
      actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      resources = statement.value.objects
      principals {
        type        = "AWS"
        identifiers = [statement.value.arn]
      }
    }
  }

  # A same-account role's IAM policy (ReadOnlyAccess: s3:Get*) would otherwise read
  # every key, including old versions. Matched on aws:PrincipalArn, which IAM does
  # not convert to a role ID, so the Deny still applies to a recreated role.
  dynamic "statement" {
    for_each = local.role_state_objects
    content {
      sid           = "OnlyOwnState${replace(title(replace(statement.key, "-", " ")), " ", "")}"
      effect        = "Deny"
      actions       = ["s3:GetObject*", "s3:PutObject*", "s3:DeleteObject*"]
      not_resources = statement.value.objects
      principals {
        type        = "*"
        identifiers = ["*"]
      }
      condition {
        test     = "ArnEquals"
        variable = "aws:PrincipalArn"
        values   = [statement.value.arn]
      }
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  provider = aws.shared

  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_bucket.json

  depends_on = [
    aws_s3_bucket_public_access_block.state,
    module.roles_shared,
  ]
}
