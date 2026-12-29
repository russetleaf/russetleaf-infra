# The edge's five buckets in russetleaf-aws (Phase 3 step 1.2 spec, "Buckets";
# lifecycles per ADR 1042), each built by modules/s3-bucket, which keeps Block Public
# Access, TLS only, encryption, incomplete multipart uploads aborted after 7 days and
# prevent_destroy on every one, so none is lost when the demo stack comes and goes.
# Replication of the media and backup buckets to the Backup account waits for Phase 1
# step 2.5 (spec 1.2 decision 5, decided B; improvement I1-172; risk R39).

resource "random_string" "bucket_suffix" {
  length  = 8
  upper   = false
  special = false
}

locals {
  suffix = random_string.bucket_suffix.result

  # Each bucket's settings, by its purpose; the name is rl-aws-<purpose>-<suffix>
  # (naming standard), with db_backups written db-backups
  buckets = {
    # The offline page, which CloudFront serves at /offline/* and for errors 502, 503
    # and 504; its one object is in OpenTofu, so no old versions are kept
    offline = {
      versioned                  = false
      expiration_days            = null
      noncurrent_expiration_days = null
    }
    # WordPress's uploads, served at /wp-content/uploads/*: old versions kept 90 days
    media = {
      versioned                  = true
      expiration_days            = null
      noncurrent_expiration_days = 90
    }
    # Loki's chunks and index from each demo. PENDING the operator: step 1.2
    # decision 9. The plan gives a 14-day expiry on the whole bucket, which Grafana
    # warns corrupts Loki's store; the default of var.loki_expiration_days is the
    # spec's recommendation, A (no bucket expiry, Loki's compactor keeps 14 days)
    loki = {
      versioned                  = false
      expiration_days            = var.loki_expiration_days
      noncurrent_expiration_days = null
    }
    # Tempo's traces from each demo, kept 7 days after it (plan step 1.2)
    tempo = {
      versioned                  = false
      expiration_days            = 7
      noncurrent_expiration_days = null
    }
    # The logical dumps taken at every demo-down: 30 days, as the disaster recovery
    # plan sets for the aws.russetleaf.dev database; versioned for step 2.5's
    # replication; SSE-KMS under their own key (kms.tf, ADR 1043; the key is PENDING
    # the operator, step 1.2 decision 6)
    db_backups = {
      versioned                  = true
      expiration_days            = 30
      noncurrent_expiration_days = 30
    }
  }

  bucket_names = { for k, v in local.buckets : k => "rl-aws-${replace(k, "_", "-")}-${local.suffix}" }

  # The two buckets CloudFront reads through origin access control. The ARN and
  # Regional endpoint follow from the name, so the edge module does not wait on the
  # buckets, and the buckets' policies can take the edge's statements without a cycle
  cloudfront_buckets = {
    for k in ["media", "offline"] : k => {
      name                 = local.bucket_names[k]
      arn                  = "arn:aws:s3:::${local.bucket_names[k]}"
      regional_domain_name = "${local.bucket_names[k]}.s3.us-east-1.amazonaws.com"
    }
  }
}

module "offline" {
  source = "../../modules/s3-bucket"

  name             = local.bucket_names.offline
  versioned        = local.buckets.offline.versioned
  policy_documents = [module.edge.offline_bucket_policy_json]
}

module "media" {
  source = "../../modules/s3-bucket"

  name                       = local.bucket_names.media
  versioned                  = local.buckets.media.versioned
  noncurrent_expiration_days = local.buckets.media.noncurrent_expiration_days
  policy_documents           = [module.edge.media_bucket_policy_json]
}

# Reached by Loki and Tempo through scoped roles of the demo stack (envs/aws), never
# through CloudFront
module "loki" {
  source = "../../modules/s3-bucket"

  name            = local.bucket_names.loki
  expiration_days = local.buckets.loki.expiration_days
}

module "tempo" {
  source = "../../modules/s3-bucket"

  name            = local.bucket_names.tempo
  expiration_days = local.buckets.tempo.expiration_days
}

module "db_backups" {
  source = "../../modules/s3-bucket"

  name                       = local.bucket_names.db_backups
  versioned                  = local.buckets.db_backups.versioned
  kms_key_arn                = aws_kms_key.db_backups.arn
  expiration_days            = local.buckets.db_backups.expiration_days
  noncurrent_expiration_days = local.buckets.db_backups.noncurrent_expiration_days
}

# The offline page (spec 1.2, "The offline page"), uploaded by OpenTofu so its content
# is reviewed in pull requests. CloudFront caches it with the managed CachingOptimized
# policy, which follows the object's Cache-Control, so a change shows within 5 minutes
resource "aws_s3_object" "offline_page" {
  bucket        = module.offline.name
  key           = "offline/index.html"
  content       = file("${path.module}/offline/index.html")
  content_type  = "text/html; charset=utf-8"
  cache_control = "max-age=300"
}
