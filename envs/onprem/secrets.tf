# The cluster's Secrets Manager entries, rl/<site>/<namespace>/<name> (naming
# standard), read by External Secrets (ADR 1050). Each has prevent_destroy. Values
# OpenTofu knows are written here; the others are set by hand, and the entries for
# later steps' keys come with those steps.

locals {
  cluster_secrets = {
    # External Secrets' own key, which step 4.2 puts in its bootstrap Secret
    "rl/onprem/external-secrets/aws-access-key" = "External Secrets' scoped IAM access key (rl-onprem-external-secrets)"
    # The tunnel token cloudflared runs with (step 4.3)
    "rl/onprem/cloudflared/tunnel-token" = "The Cloudflare tunnel rl-onprem's token"
    # Argo CD Notifications' Slack bot token, set by hand
    "rl/onprem/argocd/slack-bot-token" = "Slack russetleaf-bot's token for Argo CD Notifications (set by hand)"
    # MariaDB Operator's backup and restore Jobs' keys (step 4.5), synced into the
    # wordpress namespace by External Secrets
    "rl/onprem/wordpress/db-backup-access-key"  = "MariaDB backups' scoped IAM access key (rl-onprem-db-backup)"
    "rl/onprem/wordpress/db-restore-access-key" = "MariaDB restores' scoped IAM access key (rl-onprem-db-restore)"
    # Loki's key, and the audit archive's writer, synced into logging and logging-host
    # (step 4.6)
    "rl/onprem/logging/loki-access-key"                   = "Loki's scoped IAM access key (rl-onprem-loki)"
    "rl/onprem/logging-host/k8s-audit-archive-access-key" = "The audit archive writer's scoped IAM access key (rl-onprem-k8s-audit-archive)"
    # The Loki gateway's Basic Auth passwords, one per tenant (spec 6.3, decision 7B):
    # the gateway's users file and Alloy hold both, Grafana's main organization only apps
    "rl/onprem/logging/loki-gateway-credentials"      = "The Loki gateway's passwords for the tenants apps and security (users file)"
    "rl/onprem/logging-host/loki-gateway-credentials" = "Alloy's passwords for the Loki gateway's tenants apps and security"
    "rl/onprem/monitoring/loki-gateway-credentials"   = "Grafana's password for the Loki gateway's tenant apps"
  }
}

resource "aws_secretsmanager_secret" "cluster" {
  # checkov:skip=CKV_AWS_149:Encrypted with KMS (ADR 1050) by the AWS managed key aws/secretsmanager; reads are limited by IAM to the External Secrets user
  # checkov:skip=CKV2_AWS_57:Rotated on ADR 1061's schedule by replacing the value, not by a rotation Lambda
  for_each = local.cluster_secrets

  name        = each.key
  description = each.value

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "external_secrets_key" {
  secret_id = aws_secretsmanager_secret.cluster["rl/onprem/external-secrets/aws-access-key"].id
  secret_string = jsonencode({
    access_key_id     = aws_iam_access_key.cluster["external-secrets"].id
    secret_access_key = aws_iam_access_key.cluster["external-secrets"].secret
  })
}

# The database jobs' keys, in the same form as External Secrets' own key (step 4.5)
resource "aws_secretsmanager_secret_version" "db_keys" {
  for_each = toset(["db-backup", "db-restore"])

  secret_id = aws_secretsmanager_secret.cluster["rl/onprem/wordpress/${each.key}-access-key"].id
  secret_string = jsonencode({
    access_key_id     = aws_iam_access_key.cluster[each.key].id
    secret_access_key = aws_iam_access_key.cluster[each.key].secret
  })
}

# The logging jobs' keys, in the same form (step 4.6)
resource "aws_secretsmanager_secret_version" "logging_keys" {
  for_each = {
    "loki"              = "rl/onprem/logging/loki-access-key"
    "k8s-audit-archive" = "rl/onprem/logging-host/k8s-audit-archive-access-key"
  }

  secret_id = aws_secretsmanager_secret.cluster[each.value].id
  secret_string = jsonencode({
    access_key_id     = aws_iam_access_key.cluster[each.key].id
    secret_access_key = aws_iam_access_key.cluster[each.key].secret
  })
}

resource "aws_secretsmanager_secret_version" "tunnel_token" {
  secret_id     = aws_secretsmanager_secret.cluster["rl/onprem/cloudflared/tunnel-token"].id
  secret_string = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
}

# The Loki gateway's passwords (spec 6.3, decision 7B), one per tenant: 32 letters and
# digits each (special = false, so no ":" to break an htpasswd line and no "$" for
# Grafana's provisioning to expand), the account sign-in guide's kind "In-cluster service
# password" (generated passwords and passphrases). The same
# values go to the gateway's users file and to Alloy; Grafana's main organization gets
# apps only, since it reads only that tenant (the Security organization's data source is
# set by hand from the logging entry, grafana-security-org-missing runbook).
resource "random_password" "loki_gateway" {
  for_each = toset(["apps", "security"])

  length  = 32
  special = false
}

resource "aws_secretsmanager_secret_version" "loki_gateway" {
  for_each = {
    "rl/onprem/logging/loki-gateway-credentials"      = ["apps", "security"]
    "rl/onprem/logging-host/loki-gateway-credentials" = ["apps", "security"]
    "rl/onprem/monitoring/loki-gateway-credentials"   = ["apps"]
  }

  secret_id     = aws_secretsmanager_secret.cluster[each.key].id
  secret_string = jsonencode({ for tenant in each.value : tenant => random_password.loki_gateway[tenant].result })
}
