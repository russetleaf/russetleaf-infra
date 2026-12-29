# The S3 Pod Identity roles of aws.russetleaf.dev (Phase 3 step 1.7 spec, approach
# 3): one role per service account, each trusted by pods.eks.amazonaws.com with
# aws:SourceOrgId against the confused deputy (step 0.2 decision 2, A). Both
# workloads' AWS tools support Pod Identity: AWS's "Use pod identity with the AWS
# SDK" page gives the minimums "PHP – 3.289.0" (WordPress) and "AWS CLI – 2.15.0"
# (the seed Job), read on 2026-12-29.
#
# Not here: SES for WordPress (decision 1), the ExternalDNS role (decision 3), the
# seed Job's read of russetleaf.dev's backup bucket and key (blocked by Phase 1
# step 4.5), and the External Secrets, Load Balancer Controller and db-setup roles.

data "aws_region" "current" {}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  db_user_arn = var.proxy_resource_id == null ? null : "arn:aws:rds-db:${local.region}:${local.account_id}:dbuser:${var.proxy_resource_id}/${var.db_username}"

  roles = {
    wordpress = {
      name        = "rl-${var.site}-wordpress-app"
      description = "WordPress on aws.russetleaf.dev: the media bucket and the database through the proxy (Phase 3 step 1.7)"
      account     = var.service_accounts.wordpress
    }
    seed_job = {
      name        = "rl-${var.site}-seed-job-copy"
      description = "The seed Job: copies russetleaf.dev's media and database into aws.russetleaf.dev (Phase 3 step 1.7)"
      account     = var.service_accounts.seed_job
    }
  }
}

# Pending the operator: whether both roles' trust also requires the session tags
# aws:RequestTag/eks-cluster-name, kubernetes-namespace and kubernetes-service-account,
# as step 1.4 decision 6 (decided A) set for the step 1.4 and 1.5 roles (step 1.7
# spec, pending decision of 2026-12-29, recommendation A; russetleaf-docs #725).
# As built: aws:SourceOrgId only.
data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
    sid     = "AllowEksAuthToAssumeRoleForPodIdentity"
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceOrgId"
      values   = [var.organization_id]
    }
  }
}

resource "aws_iam_role" "this" {
  for_each = local.roles

  name               = each.value.name
  description        = each.value.description
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
  tags               = var.tags
}

# WordPress: reads, writes and deletes uploads in the media bucket, and logs in to
# the proxy with IAM tokens
data "aws_iam_policy_document" "wordpress" {
  statement {
    sid       = "ListMedia"
    actions   = ["s3:ListBucket"]
    resources = [var.media_bucket_arn]
  }

  statement {
    sid       = "ReadWriteMedia"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.media_bucket_arn}/*"]
  }

  dynamic "statement" {
    for_each = var.media_bucket_kms_key_arn == null ? [] : [var.media_bucket_kms_key_arn]
    content {
      sid       = "MediaKey"
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = [statement.value]
      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = ["s3.${local.region}.amazonaws.com"]
      }
    }
  }

  dynamic "statement" {
    for_each = local.db_user_arn == null ? [] : [local.db_user_arn]
    content {
      sid       = "ConnectThroughProxy"
      actions   = ["rds-db:connect"]
      resources = [statement.value]
    }
  }
}

# The seed Job: reads russetleaf.dev's media (cross-account, granted also by the
# bucket policy in envs/onprem), writes aws.russetleaf.dev's media bucket, and
# imports the dump through the proxy. It never deletes.
#
# The read of russetleaf.dev's backup bucket, added once Phase 1 step 4.5 fixes the
# dump prefix, limits its s3:ListBucket with an s3:prefix condition on that prefix,
# since the bucket holds other backups the seed Job must not list.
data "aws_iam_policy_document" "seed_job" {
  # Whole-bucket listing on purpose: the seed Job copies every upload, so its task
  # is the whole of both media buckets, and an s3:prefix condition would narrow
  # nothing
  statement {
    sid       = "ListMediaBuckets"
    actions   = ["s3:ListBucket"]
    resources = [var.onprem_media_bucket_arn, var.media_bucket_arn]
  }

  statement {
    sid       = "ReadOnpremMedia"
    actions   = ["s3:GetObject"]
    resources = ["${var.onprem_media_bucket_arn}/*"]
  }

  statement {
    sid       = "WriteMedia"
    actions   = ["s3:PutObject"]
    resources = ["${var.media_bucket_arn}/*"]
  }

  dynamic "statement" {
    for_each = var.media_bucket_kms_key_arn == null ? [] : [var.media_bucket_kms_key_arn]
    content {
      sid       = "MediaKey"
      actions   = ["kms:GenerateDataKey"]
      resources = [statement.value]
      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = ["s3.${local.region}.amazonaws.com"]
      }
    }
  }

  dynamic "statement" {
    for_each = local.db_user_arn == null ? [] : [local.db_user_arn]
    content {
      sid       = "ConnectThroughProxy"
      actions   = ["rds-db:connect"]
      resources = [statement.value]
    }
  }
}

resource "aws_iam_role_policy" "this" {
  for_each = local.roles

  name   = each.value.name
  role   = aws_iam_role.this[each.key].id
  policy = each.key == "wordpress" ? data.aws_iam_policy_document.wordpress.json : data.aws_iam_policy_document.seed_job.json
}

resource "aws_eks_pod_identity_association" "this" {
  for_each = local.roles

  cluster_name    = var.cluster_name
  namespace       = each.value.account.namespace
  service_account = each.value.account.name
  role_arn        = aws_iam_role.this[each.key].arn
  tags            = var.tags
}
