# aws.russetleaf.dev's Secrets Manager entries, rl/<site>/<namespace>/<name>
# (naming standard), read by External Secrets (ADR 1050). Their values are set by
# hand, as envs/onprem's hand-set entries; the database's and Valkey's secrets come
# from modules/rds-mariadb and modules/elasticache-valkey, and the SES credential of
# decision 1 (none under option A) is not here.

resource "aws_secretsmanager_secret" "app" {
  # Pending the operator (a brief is being written): whether the secrets keep the
  # AWS managed key aws/secretsmanager, as built, or take a customer-managed key
  # checkov:skip=CKV_AWS_149:Pending the operator: built with the AWS managed key aws/secretsmanager, as envs/onprem's cluster secrets (ADR 1050), until the key brief is answered; reads are limited by IAM to External Secrets' role
  # checkov:skip=CKV2_AWS_57:Rotated on ADR 1061's schedule by replacing the value at the provider (Google, Slack), not by a rotation Lambda
  for_each = var.secrets

  name                    = "rl/${var.site}/${each.key}"
  description             = each.value.description
  recovery_window_in_days = var.secret_recovery_window_days
  tags                    = var.tags
}
