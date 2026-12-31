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
    # The access key Firehose rl-org-security-events sends to Alloy in logging-aws, the
    # same value as rl/org/security-events/firehose-access-key in Security Tooling
    # (envs/security; step 7.15), set by hand. PENDING the operator (decision 9): its
    # rotation is Phase 1 step 7.15 spec decision 9 (rotation of the Firehose forwarding
    # secret), so the CKV2_AWS_57 skip below is not accepted for this entry until then.
    "rl/onprem/logging-aws/firehose-access-key" = "The access key Alloy in logging-aws accepts from Firehose rl-org-security-events (step 7.15; set by hand)"
  }
}

resource "aws_secretsmanager_secret" "cluster" {
  # checkov:skip=CKV_AWS_149:PENDING the operator (step 2.3 spec, decision 1): no record states the requirement for the AWS managed key aws/secretsmanager rather than a customer managed key (cryptography inventory); used only for the cluster's entries rl/onprem/*; limited by that key's AWS-set policy, which allows use only through Secrets Manager by principals of the account, IAM reads limited to External Secrets' user, and CloudTrail recording every read (ADR 1050)
  # checkov:skip=CKV2_AWS_57:Requirement: the scoped IAM access keys are made new by OpenTofu and the Cloudflare and Slack tokens only at their providers, and ADR 1019 rejects custom rotation Lambdas for the Cloudflare, Slack and Google OAuth tokens; used only for the cluster's entries rl/onprem/*; limited by rotation by hand on ADR 1061's schedule (the scoped keys every 90 days until step 9.1, the others on its listed events), IAM reads limited to External Secrets' user, and CloudTrail recording every read (ADR 1050); for rl/onprem/logging-aws/firehose-access-key, PENDING the operator (Phase 1 step 7.15 spec, decision 9, rotation of the Firehose forwarding secret), as for its Security Tooling copy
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
