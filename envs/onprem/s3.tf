# The cluster's buckets in russetleaf-onprem (Phase 1 step 2.3 spec, "Approach";
# lifecycles per ADR 1042 and its 2026-12-23 update), each built by modules/s3-bucket.

resource "random_string" "bucket_suffix" {
  length  = 8
  upper   = false
  special = false
}

locals {
  suffix = random_string.bucket_suffix.result

  bucket_names = {
    media       = "rl-onprem-media-${local.suffix}"
    db_backups  = "rl-onprem-db-backups-${local.suffix}"
    logs        = "rl-onprem-logs-${local.suffix}"
    traces      = "rl-onprem-traces-${local.suffix}"
    access_logs = "rl-onprem-s3-access-logs-${local.suffix}"
  }
  staging_bucket_names = {
    media = "rl-onprem-staging-media-${local.suffix}"
  }
}

# WordPress's uploads (step 5.2): old versions kept 90 days; the media distribution
# (media.tf) may read the uploads/ prefix and nothing else
module "media" {
  source = "../../modules/s3-bucket"

  name                       = local.bucket_names.media
  versioned                  = true
  noncurrent_expiration_days = 90
  access_logging             = true
  access_log_bucket          = module.access_logs.name
  policy_documents           = [module.media_distribution.bucket_policy_json]
}

# MariaDB's backups: SSE-KMS under their own key (ADR 1043); 30 days; versioned for
# step 2.5's replication to the Backup account; their object reads and writes are in
# the organization trail (decision 5, envs/security)
module "db_backups" {
  source = "../../modules/s3-bucket"

  name                       = local.bucket_names.db_backups
  versioned                  = true
  kms_key_arn                = aws_kms_key.db_backups.arn
  expiration_days            = 30
  noncurrent_expiration_days = 30
  access_logging             = true
  access_log_bucket          = module.access_logs.name
}

# Loki's chunks and index (step 4.6) and Tempo's traces (step 7.4): no expiry rule,
# since Loki's compactor and Tempo's block retention delete what has aged out, and "A
# blanket 'delete everything older than N days' rule will eventually remove objects
# that Loki must keep, which corrupts the store" (decision 6). No access logging: only
# their scoped keys touch them (S3.9 suppressed, decision 4)
module "logs" {
  source = "../../modules/s3-bucket"

  name = local.bucket_names.logs
}

module "traces" {
  source = "../../modules/s3-bucket"

  name = local.bucket_names.traces
}

# The media, backup and staging media buckets' server access logs (decision 4): SSE-S3 and no Object
# Lock, as server access logging requires; "The destination bucket must be in the same
# AWS Region and AWS account as the source bucket"; kept 90 days
data "aws_iam_policy_document" "access_logs" {
  statement {
    sid       = "S3ServerAccessLogsPolicy"
    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::${local.bucket_names.access_logs}/*"]
    principals {
      type        = "Service"
      identifiers = ["logging.s3.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:s3:::${local.bucket_names.media}", "arn:aws:s3:::${local.bucket_names.db_backups}", "arn:aws:s3:::${local.staging_bucket_names.media}"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.aws_account_id]
    }
  }
}

module "access_logs" {
  source = "../../modules/s3-bucket"

  name             = local.bucket_names.access_logs
  expiration_days  = 90
  policy_documents = [data.aws_iam_policy_document.access_logs.json]
}

# Staging (step 5.6): a copy of the media bucket, tagged Env=staging; it holds copies of
# people's uploads, so its server access logs are kept like the media bucket's (decision 4,
# as the operator applied it to staging on 2026-12-24)
module "staging_media" {
  source = "../../modules/s3-bucket"
  providers = {
    aws = aws.staging
  }

  name              = local.staging_bucket_names.media
  access_logging    = true
  access_log_bucket = module.access_logs.name
}
