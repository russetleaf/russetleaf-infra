# RDS Proxy in front of the instance (ADR 3007): TLS required, and clients log in
# with IAM tokens. How the proxy logs in to the database is var.proxy_auth_scheme,
# by step 1.6 decision 2 (decided 2026-12-29: A; IAM_AUTH if the spike passes):
#
# - IAM_AUTH: end-to-end IAM ("default_auth_scheme" IAM_AUTH). No secret; the
#   proxy's role has rds-db:connect on the instance's application user, and the
#   instance has IAM database authentication on.
# - SECRETS: the application user's password in Secrets Manager, set by OpenTofu
#   from an ephemeral value through a write-only argument (never in state), and a
#   proxy role that reads only that secret.

locals {
  app_secret_name = "rl/${var.site}/wordpress/db-${var.app_username}"
  proxy_role_name = "rl-${var.site}-rds-proxy-${var.app_username}"
  # Under SECRETS only, the proxy reads its secret, so its role needs the key
  proxy_reads_secrets_key = !local.iam_auth
  # The proxy's resource ID (prx-...), which clients' rds-db:connect names
  proxy_resource_id = element(split(":", aws_db_proxy.this.arn), 6)
}

ephemeral "aws_secretsmanager_random_password" "app" {
  count = local.iam_auth ? 0 : 1

  password_length     = 40
  exclude_punctuation = true
}

resource "aws_secretsmanager_secret" "app" {
  # The demo stack's secrets key, alias/rl-aws-secrets (step 1.6 decision 7: B):
  # its policy lets only the proxy's and db-setup's roles decrypt, through Secrets
  # Manager
  # checkov:skip=CKV2_AWS_57:Requirement: the SECRETS fallback only (step 1.6 decision 2: A drops this secret once the spike shows IAM from the proxy to MariaDB works), for the proxy to log in as wordpress. Scope: read only by the proxy and db-setup roles through alias/rl-aws-secrets (decision 7: B), created anew with every demo stack. Rotation, the plan fallback of alternating users every 30 days, is built when var.wordpress_secret_rotation_lambda_arn is set; with it null there is none, PENDING step 1.6 decision 2 spike result
  count = local.iam_auth ? 0 : 1

  name        = local.app_secret_name
  description = "The ${var.app_username} database user's password, read by the RDS Proxy ${var.name}"
  kms_key_id  = var.secrets_kms_key_arn
  # Created and destroyed with the demo stack: a recovery window would keep the
  # name taken at the next demo-up
  recovery_window_in_days = 0
  tags                    = var.tags
}

resource "aws_secretsmanager_secret_version" "app" {
  count = local.iam_auth ? 0 : 1

  secret_id = aws_secretsmanager_secret.app[0].id
  # The form RDS Proxy reads: the username and password keys
  secret_string_wo = jsonencode({
    username = var.app_username
    password = ephemeral.aws_secretsmanager_random_password.app[0].random_password
  })
  secret_string_wo_version = 1
}

resource "aws_secretsmanager_secret_rotation" "app" {
  count = !local.iam_auth && var.wordpress_secret_rotation_lambda_arn != null ? 1 : 0

  secret_id           = aws_secretsmanager_secret.app[0].id
  rotation_lambda_arn = var.wordpress_secret_rotation_lambda_arn

  rotation_rules {
    automatically_after_days = 30
  }
}

data "aws_iam_policy_document" "proxy_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["rds.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "proxy" {
  name               = local.proxy_role_name
  description        = "RDS Proxy ${var.name}: logs in to the database as ${var.app_username}"
  assume_role_policy = data.aws_iam_policy_document.proxy_trust.json
  tags               = var.tags
}

data "aws_iam_policy_document" "proxy" {
  # End-to-end IAM: the application user on this instance only
  dynamic "statement" {
    for_each = local.iam_auth ? [1] : []
    content {
      sid       = "ConnectAsAppUser"
      actions   = ["rds-db:connect"]
      resources = ["arn:aws:rds-db:${local.region}:${local.account_id}:dbuser:${aws_db_instance.this.resource_id}/${var.app_username}"]
    }
  }

  # The secret only
  dynamic "statement" {
    for_each = local.iam_auth ? [] : [1]
    content {
      sid       = "ReadAppSecret"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [aws_secretsmanager_secret.app[0].arn]
    }
  }

  # Its key, alias/rl-aws-secrets, only to decrypt that secret through Secrets
  # Manager (decision 7: B); the key's policy names this role among its readers
  dynamic "statement" {
    for_each = local.proxy_reads_secrets_key ? [1] : []
    content {
      sid       = "DecryptAppSecret"
      actions   = ["kms:Decrypt"]
      resources = [var.secrets_kms_key_arn]
      condition {
        test     = "StringEquals"
        variable = "kms:ViaService"
        values   = ["secretsmanager.${local.region}.amazonaws.com"]
      }
      condition {
        test     = "StringEquals"
        variable = "kms:EncryptionContext:SecretARN"
        values   = [aws_secretsmanager_secret.app[0].arn]
      }
    }
  }
}

resource "aws_iam_role_policy" "proxy" {
  name   = local.proxy_role_name
  role   = aws_iam_role.proxy.id
  policy = data.aws_iam_policy_document.proxy.json
}

resource "aws_db_proxy" "this" {
  name                   = var.name
  engine_family          = "MYSQL"
  require_tls            = true
  role_arn               = aws_iam_role.proxy.arn
  vpc_subnet_ids         = var.private_subnet_ids
  vpc_security_group_ids = [aws_security_group.proxy.id]
  idle_client_timeout    = 1800
  debug_logging          = false
  # IAM_AUTH: clients log in with IAM, and the proxy logs in to the database with
  # IAM; NONE: the auth entry below says how
  default_auth_scheme = local.iam_auth ? "IAM_AUTH" : "NONE"
  tags                = var.tags

  dynamic "auth" {
    for_each = local.iam_auth ? [] : [1]
    content {
      description = "The ${var.app_username} user: IAM tokens from clients, the secret to the database"
      auth_scheme = "SECRETS"
      iam_auth    = "REQUIRED"
      secret_arn  = aws_secretsmanager_secret.app[0].arn
      username    = var.app_username
    }
  }

  depends_on = [aws_iam_role_policy.proxy]

  lifecycle {
    precondition {
      condition     = local.iam_auth || var.secrets_manager_endpoint_security_group_id != null
      error_message = "Under SECRETS, the proxy reads its secret from Secrets Manager: give secrets_manager_endpoint_security_group_id, the interface endpoint's security group."
    }
  }
}

resource "aws_db_proxy_default_target_group" "this" {
  db_proxy_name = aws_db_proxy.this.name

  connection_pool_config {
    max_connections_percent      = 90
    max_idle_connections_percent = 50
    connection_borrow_timeout    = 120
  }
}

resource "aws_db_proxy_target" "this" {
  db_proxy_name          = aws_db_proxy.this.name
  target_group_name      = aws_db_proxy_default_target_group.this.name
  db_instance_identifier = aws_db_instance.this.identifier
}
