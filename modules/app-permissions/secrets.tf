# aws.russetleaf.dev's Secrets Manager entries, rl/<site>/<namespace>/<name>
# (naming standard), read by External Secrets (ADR 1050). Their values are set by
# hand, as envs/onprem's hand-set entries; the database's and Valkey's secrets come
# from modules/rds-mariadb and modules/elasticache-valkey, and the SES credential of
# decision 1 (none under option A) is not here.

resource "aws_secretsmanager_secret" "app" {
  # The demo stack's secrets key, alias/rl-aws-secrets (step 1.6 decision 7: B): of
  # the roles that read these entries, its policy names only External Secrets', and
  # only through Secrets Manager
  # checkov:skip=CKV2_AWS_57:PENDING step 1.7 decision 4: no requirement stated yet. The intended reason (rotation on ADR 1061's schedule by replacing the value at Google or Slack, not by a rotation Lambda) does not hold while the hand-set value is lost at every demo-down; the requirement, scope and controls are written once decision 4 is answered
  for_each = var.secrets

  name                    = "rl/${var.site}/${each.key}"
  description             = each.value.description
  kms_key_id              = var.secrets_kms_key_arn
  recovery_window_in_days = var.secret_recovery_window_days
  tags                    = var.tags
}
