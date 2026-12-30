# The Pod Identity roles of aws.russetleaf.dev's workloads (Phase 3 step 1.7 spec,
# approach 3): one role per service account, each trusted by pods.eks.amazonaws.com
# with aws:SourceOrgId against the confused deputy (step 0.2 decision 2, A). The
# workloads' AWS tools support Pod Identity: AWS's "Use pod identity with the AWS
# SDK" page gives the minimums "PHP – 3.289.0" (WordPress) and "AWS CLI – 2.15.0"
# (the seed Job and the db-setup Job), read on 2026-12-29.
#
# Not here: SES for WordPress (decision 1), the ExternalDNS role (decision 3), the
# seed Job's read of russetleaf.dev's backup bucket and key (blocked by Phase 1
# step 4.5), and the External Secrets and Load Balancer Controller roles.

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
    # Improvement I1-205. Pending the operator: which service account this role
    # trusts. The step 1.7 spec names the role but not its service account, and
    # which workload may assume a role is a credential's permission; as built,
    # wordpress/db-setup, the name the step 3.1 overlay's build gave its PreSync Job
    # (russetleaf-gitops, branch agent/p3-3.1-wordpress-aws), an input
    db_setup = {
      name        = "rl-${var.site}-db-setup-secrets"
      description = "The db-setup Job: reads the database's master secret to create the wordpress user (Phase 3 step 1.7)"
      account     = var.service_accounts.db_setup
    }
  }

  policies = {
    wordpress = data.aws_iam_policy_document.wordpress.json
    seed_job  = data.aws_iam_policy_document.seed_job.json
    db_setup  = data.aws_iam_policy_document.db_setup.json
  }
}

# Pending the operator: whether the roles' trust also requires the session tags
# aws:RequestTag/eks-cluster-name, kubernetes-namespace and kubernetes-service-account,
# as step 1.4 decision 6 (decided A) set for the step 1.4 and 1.5 roles (step 1.7
# spec, pending decision of 2026-12-29, recommendation A; russetleaf-docs #725). That
# brief names the WordPress and seed-job roles. The db-setup role (I1-205) has its
# own briefs in the step 1.7 spec, "Pending decisions 2026-12-29: the db-setup
# role's service account and trust" (russetleaf-docs #776): decision 1 of 2, which
# service account it trusts (built as option A, wordpress/db-setup), and decision 2
# of 2, whether its trust requires the session tags (recommendation A). Until those
# are answered it shares this pending trust. As built: aws:SourceOrgId only.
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

# The db-setup Job (step 3.1's PreSync Job): reads the secrets it logs in with, the
# RDS-managed master secret and, on the spike's fallback, the wordpress user's
# secret (step 1.6 decision 2), and decrypts them under alias/rl-aws-secrets through
# Secrets Manager only (step 1.6 decision 7, B). It reads no other secret and
# writes none.
data "aws_iam_policy_document" "db_setup" {
  statement {
    sid       = "ReadDatabaseSecrets"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = var.db_setup_secret_arns
  }

  statement {
    sid       = "SecretsKey"
    actions   = ["kms:Decrypt"]
    resources = [var.secrets_kms_key_arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "this" {
  for_each = local.roles

  name   = each.value.name
  role   = aws_iam_role.this[each.key].id
  policy = local.policies[each.key]
}

resource "aws_eks_pod_identity_association" "this" {
  for_each = local.roles

  cluster_name    = var.cluster_name
  namespace       = each.value.account.namespace
  service_account = each.value.account.name
  role_arn        = aws_iam_role.this[each.key].arn
  tags            = var.tags
}
