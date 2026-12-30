# RDS for MariaDB for aws.russetleaf.dev (Phase 3 plan step 1.6, ADR 3007), created
# and destroyed with the demo stack. The content is kept between demos in a final
# snapshot that the next apply restores.

data "aws_region" "current" {}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  iam_auth = var.proxy_auth_scheme == "IAM_AUTH"

  # GuardDuty RDS Protection's login monitoring covers MariaDB from 11.4.10
  # (decision 3)
  engine_parts             = [for part in split(".", var.engine_version) : tonumber(part)]
  engine_guardduty_capable = local.engine_parts[2] >= 10

  # The restore logic (spec approach 4). The Resource Groups Tagging API lists the
  # account's tagged RDS snapshots without failing when there are none, which the
  # aws_db_snapshot data source does not; the final snapshots carry the instance's
  # tags (copy_tags_to_snapshot, and the provider's default tags). The time format
  # sorts by name, so the last match is the newest
  snapshot_ids = [
    for mapping in data.aws_resourcegroupstaggingapi_resources.snapshots.resource_tag_mapping_list :
    element(split(":snapshot:", mapping.resource_arn), 1)
  ]
  final_snapshots = sort([
    for id in local.snapshot_ids : id
    if can(regex("^${var.final_snapshot_prefix}-[0-9]{8}t[0-9]{6}z$", id))
  ])
  restore_snapshot = var.restore_from_final_snapshot && length(local.final_snapshots) > 0 ? local.final_snapshots[length(local.final_snapshots) - 1] : null

  # The time in the name is the plan time of the apply that created the instance,
  # not the time of the destroy that takes the snapshot: OpenTofu passes the
  # identifier stored at creation to DeleteDBInstance, and ignore_changes keeps it.
  # Each demo creates one instance and takes one final snapshot, so the names still
  # sort in the order the snapshots were taken. RDS stores identifiers in lower case
  # (decision 1)
  final_snapshot_identifier = "${var.final_snapshot_prefix}-${lower(formatdate("YYYYMMDD'T'hhmmss'Z'", plantimestamp()))}"
}

data "aws_resourcegroupstaggingapi_resources" "snapshots" {
  resource_type_filters = ["rds:snapshot"]
}

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = var.private_subnet_ids
  tags       = var.tags
}

# TLS on every connection, 1.2 or later (ADR 1043). require_secure_transport is
# dynamic; tls_version is static, so it takes effect at the first boot
resource "aws_db_parameter_group" "this" {
  name   = var.name
  family = "mariadb11.4"
  tags   = var.tags

  parameter {
    name  = "require_secure_transport"
    value = "1"
  }

  parameter {
    name         = "tls_version"
    value        = "TLSv1.2,TLSv1.3"
    apply_method = "pending-reboot"
  }
}

# PENDING the operator: the log groups' key is the step 1.6 spec's pending decision of
# 2026-12-29 on the RDS log groups' key (cryptography). Step 1.4's decision 8 covers
# only the EKS audit log; these are built as option A, CloudWatch Logs' own encryption.
# Under B they take alias/rl-aws-rds through a kms_key_arn input, and the skip goes.
resource "aws_cloudwatch_log_group" "db" {
  # checkov:skip=CKV_AWS_158:PENDING the operator, step 1.6 spec pending decision 2026-12-29 on the RDS log groups' key (cryptography), built as option A, CloudWatch Logs' own AES-GCM encryption. Requirement: the instance's error and slow query logs for the demo session and its load tests; used only for that. Controls: IAM in russetleaf-aws, 7-day retention, destroyed with the demo stack
  # checkov:skip=CKV_AWS_338:PENDING the operator, Phase 3 step 1.6 spec decision 9 (how long the RDS instance's log groups keep their logs; the check asks for at least 1 year). As built: 7 days; the error and slow query logs serve the demo session and its load tests only; controls: IAM in russetleaf-aws, destroyed with the demo stack
  for_each = toset(["error", "slowquery"])

  name              = "/aws/rds/instance/${var.name}/${each.key}"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_db_instance" "this" {
  # checkov:skip=CKV_AWS_293:PENDING the operator, Phase 3 step 1.6 spec decision 10 (whether the RDS instance has deletion protection; ADR 3006 sets only that the demo stack is destroyed after every demo). As built: off, so demo-down can delete the instance; controls: skip_final_snapshot false, the final snapshot restored at the next demo-up, the key in envs/aws-edge with prevent_destroy
  # checkov:skip=CKV_AWS_118:PENDING the operator, Phase 3 step 1.6 spec decision 12 (whether the RDS instance has Enhanced Monitoring, its operating-system metrics; Security Hub RDS.6; russetleaf-docs #893). As built: option A, off, since the Phase 3 design lists only CloudWatch Database Insights; Database Insights in Standard mode gives database load and the top SQL statements, and the CloudWatch metrics feed the step 1.7 alarms; used only for the demo instance, destroyed with the demo stack
  # checkov:skip=CKV_AWS_161:IAM database authentication on the instance follows step 1.6 decision 2 (var.proxy_auth_scheme), on under IAM_AUTH and off only under the SECRETS fallback; the security group admits the proxy, whose clients log in with IAM tokens over TLS, and, by step 1.6 decision 8 (B), the db-setup Job from the EKS pods, which logs in straight to the instance as the RDS-managed master user over TLS (require_secure_transport)
  identifier     = var.name
  engine         = "mariadb"
  engine_version = var.engine_version
  instance_class = var.instance_class
  multi_az       = var.multi_az

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.kms_key_arn

  db_subnet_group_name   = aws_db_subnet_group.this.name
  parameter_group_name   = aws_db_parameter_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false

  # The master password exists only in Secrets Manager, generated and rotated by RDS,
  # under the demo stack's secrets key (decision 7: B). RDS cannot change this key
  # once it manages the secret; the instance is new with every demo
  username                      = var.master_username
  manage_master_user_password   = true
  master_user_secret_kms_key_id = var.secrets_kms_key_arn

  iam_database_authentication_enabled = local.iam_auth

  backup_retention_period    = 7
  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = true
  apply_immediately          = true

  # CloudWatch Database Insights in Standard mode: 7 days of database load and top
  # SQL, free (Phase 3 design)
  database_insights_mode                = "standard"
  performance_insights_enabled          = true
  performance_insights_retention_period = 7
  performance_insights_kms_key_id       = var.kms_key_arn

  enabled_cloudwatch_logs_exports = ["error", "slowquery"]

  deletion_protection       = false
  skip_final_snapshot       = false
  final_snapshot_identifier = local.final_snapshot_identifier
  snapshot_identifier       = local.restore_snapshot

  tags = var.tags

  lifecycle {
    # A later apply that finds a newer snapshot, or a new plan time, must never
    # replace the running database
    ignore_changes = [snapshot_identifier, final_snapshot_identifier]

    precondition {
      condition     = !var.guardduty_rds_login_monitoring || local.engine_guardduty_capable
      error_message = "GuardDuty RDS Protection's login monitoring covers MariaDB 11.4 from 11.4.10 (step 1.6 decision 3)."
    }
  }

  depends_on = [aws_cloudwatch_log_group.db]
}
