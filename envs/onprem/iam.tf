# The cluster's scoped IAM users (Phase 1 step 2.3 spec, decisions 1-3), until step 9.1
# replaces them with keyless access. One user per job, under the path
# /rl-onprem-cluster/, the only path the DenyIAMUsers SCP allows ("NotResource":
# "arn:aws:iam::<onprem>:user/rl-onprem-cluster/*"). Each user is in a group of its own
# that holds the job's policy, since IAM.2 fails "if your IAM users have policies
# attached". Each access key is created in the step that first uses it, so none sits
# unused (IAM.22, 45 days): in this step only External Secrets' (step 4.2).

locals {
  cluster_path = "/rl-onprem-cluster/"
  secret_arn   = "arn:aws:secretsmanager:us-east-1:${var.aws_account_id}:secret"
  ses_identity = "arn:aws:ses:us-east-1:${var.aws_account_id}:identity/russetleaf.dev"

  # MariaDB's backups are under this prefix (s3.prefix: mariadb in the Backup
  # wordpress-6h, russetleaf-gitops platform/mariadb/; MariaDB Operator adds the slash,
  # and lists and names its objects with it), so the backup, restore and staging keys
  # reach only those objects (project review 2026-12-27, finding 7b)
  db_backups_prefix = "mariadb/"
  # ListBucket limited to that prefix: "You can use the s3:prefix condition key to
  # limit the response of the ListObjectsV2 API operation to key names with a specific
  # prefix" (Amazon S3 User Guide, bucket policy examples using condition keys).
  # ListBucketMultipartUploads has no s3:prefix key (Service Authorization Reference),
  # so it stays in a statement of its own, unconditioned.
  db_backups_list_condition = [{ test = "StringLike", variable = "s3:prefix", values = ["${local.db_backups_prefix}*"] }]

  # The replica recovery's physical backups (s3.prefix: mariadb-physical in the
  # PhysicalBackup mariadb-replica-bootstrap, russetleaf-gitops platform/mariadb/), and
  # its key's ListBucket limited to it. A sibling of db_backups_prefix, not inside it: a
  # physical backup holds every database user's password hash, and the backup, restore
  # and staging keys, scoped to "mariadb/*" above, do not match "mariadb-physical/..."
  # (operator's decision, 2026-12-27)
  db_physical_backups_prefix         = "mariadb-physical/"
  db_physical_backups_list_condition = [{ test = "StringLike", variable = "s3:prefix", values = ["${local.db_physical_backups_prefix}*"] }]

  # Each job's statements: Sid => { actions, resources, effect (Allow when left out),
  # conditions (none when left out) }
  cluster_jobs = {
    # Reads the cluster's secrets (ADR 1050), and nothing else
    "external-secrets" = {
      ReadClusterSecrets = {
        actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
        resources = ["${local.secret_arn}:rl/onprem/*"]
      }
      # Its own key is never synced into the cluster (it is copied in by hand, the
      # credential leak runbook), so no ExternalSecret in any namespace may read it
      # (step 4.2, decision log 2026-12-26)
      DenyOwnKey = {
        effect    = "Deny"
        actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
        resources = ["${local.secret_arn}:rl/onprem/external-secrets/*"]
      }
    }
    # WordPress's uploads (step 5.x)
    "wordpress" = {
      ListMedia = {
        actions   = ["s3:ListBucket"]
        resources = [module.media.arn]
      }
      ReadWriteMedia = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
        resources = ["${module.media.arn}/*"]
      }
    }
    # Writes backups and cannot read them (the key also allows it Decrypt, which a
    # multipart upload needs)
    "db-backup" = {
      ListBackups = {
        actions    = ["s3:ListBucket"]
        resources  = [module.db_backups.arn]
        conditions = local.db_backups_list_condition
      }
      ListUploads = {
        actions   = ["s3:ListBucketMultipartUploads"]
        resources = [module.db_backups.arn]
      }
      WriteBackups = {
        actions   = ["s3:PutObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
        resources = ["${module.db_backups.arn}/${local.db_backups_prefix}*"]
      }
    }
    # MariaDB Operator's replica recovery (step 4.5): its PhysicalBackup Job writes a
    # mariadb-backup of a member, and the restore Job reads it back into the failed
    # replica, so the key lists, writes and reads the physical prefix. It never deletes:
    # the operator deletes "backups files in the specified storage older than the
    # retention period" after each backup (physical_backup.md, v26.10.2), and the
    # template's 60-day maxRetention outlasts the bucket's 30-day lifecycle rule. No
    # ListBucketMultipartUploads or ListMultipartUploadParts: the operator's S3 client
    # (minio-go) lists objects, puts, gets, stats and removes only (pkg/minio/minio.go),
    # and a failed multipart upload is aborted, or removed by the bucket's 7-day rule.
    # The key also allows it GenerateDataKey and Decrypt (kms.tf).
    # PENDING the operator: step 4.5 pending decision 3 of 3 (2026-12-28 section of the
    # step 4.5 spec), Security Hub's IAM.22 for this key, which a recovery-only template
    # can leave unused for more than 45 days (options: a monthly run of the template, a
    # suppression, or the key kept inactive).
    "db-physical-backup" = {
      ListPhysicalBackups = {
        actions    = ["s3:ListBucket"]
        resources  = [module.db_backups.arn]
        conditions = local.db_physical_backups_list_condition
      }
      ReadWritePhysicalBackups = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:AbortMultipartUpload"]
        resources = ["${module.db_backups.arn}/${local.db_physical_backups_prefix}*"]
      }
    }
    # Reads backups (ADR 1043's restore Job)
    "db-restore" = {
      ListBackups = {
        actions    = ["s3:ListBucket"]
        resources  = [module.db_backups.arn]
        conditions = local.db_backups_list_condition
      }
      ReadBackups = {
        actions   = ["s3:GetObject"]
        resources = ["${module.db_backups.arn}/${local.db_backups_prefix}*"]
      }
    }
    # Loki's bucket (step 4.6)
    "loki" = {
      ListLogs = {
        actions   = ["s3:ListBucket"]
        resources = [module.logs.arn]
      }
      ReadWriteLogs = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        resources = ["${module.logs.arn}/*"]
      }
    }
    # Writes the API server's audit log to the Log Archive's Object Lock bucket
    # rl-org-k8s-audit-<suffix>, under its prefix only, and cannot read, list or delete
    # it (ADR 1033; step 4.6 spec, decisions 4 and 5). The bucket is in another account
    # with a generated suffix, so the name is matched by pattern; the bucket's own policy
    # names this user, so no other bucket accepts the writes
    "k8s-audit-archive" = {
      WriteAuditArchive = {
        actions   = ["s3:PutObject"]
        resources = ["arn:aws:s3:::rl-org-k8s-audit-*/rl-onprem/*"]
      }
    }
    # Tempo's bucket (step 7.4), with the object tagging Tempo needs
    "tempo" = {
      ListTraces = {
        actions   = ["s3:ListBucket"]
        resources = [module.traces.arn]
      }
      ReadWriteTraces = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:GetObjectTagging", "s3:PutObjectTagging"]
        resources = ["${module.traces.arn}/*"]
      }
    }
    # On-demand staging (step 5.6): reads the production backups, writes only staging's
    # bucket; its secrets come with step 5.6's namespace
    "staging" = {
      ListBackups = {
        actions    = ["s3:ListBucket"]
        resources  = [module.db_backups.arn]
        conditions = local.db_backups_list_condition
      }
      ListStagingMedia = {
        actions   = ["s3:ListBucket"]
        resources = [module.staging_media.arn]
      }
      ReadBackups = {
        actions   = ["s3:GetObject"]
        resources = ["${module.db_backups.arn}/${local.db_backups_prefix}*"]
      }
      ReadWriteStagingMedia = {
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
        resources = ["${module.staging_media.arn}/*"]
      }
    }
    # The site's mail through SES SMTP (step 5.2), from the domain only
    "ses-smtp" = {
      SendFromDomain = {
        actions   = ["ses:SendRawEmail"]
        resources = [local.ses_identity]
      }
    }
  }

  # The jobs whose access key exists; each later step adds its own
  cluster_keys = toset(["external-secrets", "db-backup", "db-restore", "db-physical-backup", "loki", "k8s-audit-archive"])
}

resource "aws_iam_user" "cluster" {
  # checkov:skip=CKV_AWS_273:The cluster cannot use SSO; scoped users under the SCP's exception until step 9.1's keyless access
  for_each = local.cluster_jobs

  name = "rl-onprem-${each.key}"
  path = local.cluster_path
}

resource "aws_iam_group" "cluster" {
  for_each = local.cluster_jobs

  name = "rl-onprem-${each.key}"
  path = local.cluster_path
}

resource "aws_iam_user_group_membership" "cluster" {
  for_each = local.cluster_jobs

  user   = aws_iam_user.cluster[each.key].name
  groups = [aws_iam_group.cluster[each.key].name]
}

data "aws_iam_policy_document" "cluster" {
  for_each = local.cluster_jobs

  dynamic "statement" {
    for_each = each.value
    content {
      sid       = statement.key
      effect    = try(statement.value.effect, "Allow")
      actions   = statement.value.actions
      resources = statement.value.resources

      dynamic "condition" {
        for_each = try(statement.value.conditions, [])
        content {
          test     = condition.value.test
          variable = condition.value.variable
          values   = condition.value.values
        }
      }
    }
  }
}

resource "aws_iam_group_policy" "cluster" {
  for_each = local.cluster_jobs

  name   = "rl-onprem-${each.key}"
  group  = aws_iam_group.cluster[each.key].name
  policy = data.aws_iam_policy_document.cluster[each.key].json
}

# Rotated every 90 days (ADR 1061) with -replace: the new key is created, and written
# to Secrets Manager, before the old one is deleted, all in the same apply. No key is
# kept working across the change: a Kubernetes Secret External Secrets syncs holds the
# deleted key until its next refresh (or a forced sync), and External Secrets' own key
# is never synced (DenyOwnKey) but copied into the cluster by hand (ADR 1050's
# 2026-12-26 update), so from the apply until that copy every refresh fails (the
# credential leak runbook). The secret is in the encrypted state (ADR 1054).
resource "aws_iam_access_key" "cluster" {
  for_each = local.cluster_keys

  user = aws_iam_user.cluster[each.key].name

  lifecycle {
    create_before_destroy = true
  }
}
