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

# Pending the operator: spec 5.6 question 11.2 (the restore key's second copy below).
# On-demand staging's entries (step 5.6), through the staging provider, so they carry
# Env=staging. Each namespace's ExternalSecrets read only rl/onprem/<namespace>/ keys
# (step 6.1's rule, improvement I1-33), so the restore key has a second entry under
# wordpress-staging, written from the same access key as rl/onprem/wordpress/..., and the
# runner's Slack token is a copy of Argo CD's under the runners' namespace. Written here:
# the restore key and the staging media key (decision 3A), and the Access service token
# (cloudflare.tf). Set by hand (the staging test setup guide), as JSON with the field
# token: the Argo CD account staging-test's token and the Slack bot token.
locals {
  staging_secrets = {
    "rl/onprem/wordpress-staging/db-restore-access-key"                     = "MariaDB restores' scoped IAM access key (rl-onprem-db-restore), for staging's bootstrapFrom"
    "rl/onprem/wordpress-staging/media-access-key"                          = "Staging media's scoped IAM access key (rl-onprem-staging)"
    "rl/onprem/wordpress-staging/cloudflare-service-token"                  = "Cloudflare Access service token rl-onprem-staging-test, for staging's ZAP scan"
    "rl/onprem/actions-runner-controller-runners/argocd-staging-test-token" = "Argo CD account staging-test's API token, for the staging runner (set by hand)"
    "rl/onprem/actions-runner-controller-runners/slack-bot-token"           = "Slack russetleaf-bot's token, for the staging runner's result posts (set by hand)"
  }
}

resource "aws_secretsmanager_secret" "staging" {
  # checkov:skip=CKV_AWS_149:Encrypted with KMS (ADR 1050) by the AWS managed key aws/secretsmanager; reads are limited by IAM to the External Secrets user
  # checkov:skip=CKV2_AWS_57:Rotated on ADR 1061's schedule by replacing the value, not by a rotation Lambda
  provider = aws.staging
  for_each = local.staging_secrets

  name        = each.key
  description = each.value

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "staging_keys" {
  provider = aws.staging
  for_each = {
    "db-restore" = "rl/onprem/wordpress-staging/db-restore-access-key"
    "staging"    = "rl/onprem/wordpress-staging/media-access-key"
  }

  secret_id = aws_secretsmanager_secret.staging[each.value].id
  secret_string = jsonencode({
    access_key_id     = aws_iam_access_key.cluster[each.key].id
    secret_access_key = aws_iam_access_key.cluster[each.key].secret
  })
}

resource "aws_secretsmanager_secret_version" "staging_service_token" {
  provider  = aws.staging
  secret_id = aws_secretsmanager_secret.staging["rl/onprem/wordpress-staging/cloudflare-service-token"].id
  secret_string = jsonencode({
    client_id     = cloudflare_zero_trust_access_service_token.staging_test.client_id
    client_secret = cloudflare_zero_trust_access_service_token.staging_test.client_secret
  })
}
