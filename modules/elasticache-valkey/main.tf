# ElastiCache Valkey for aws.russetleaf.dev (Phase 3 plan step 1.6, ADR 3007): a
# primary and a replica, Multi-AZ, TLS required, and an AUTH token generated from an
# ephemeral value on every demo-up and written through write-only arguments to the
# replication group and to Secrets Manager, never to state. The token changes with
# every demo, since the stack is created anew, so no rotation job is needed.

locals {
  token_secret_name = "rl/${var.site}/wordpress/valkey-auth"
}

# AUTH tokens are printable ASCII without spaces, double quotes, slashes or at
# signs; letters and digits only meet that. Generated locally by the random
# provider, which the tests run unmocked, since a mocked value fails the token's
# length check
ephemeral "random_password" "token" {
  length  = 64
  special = false
}

resource "aws_secretsmanager_secret" "token" {
  # The demo stack's secrets key, alias/rl-aws-secrets (step 1.6 decision 7: B):
  # its policy lets only External Secrets' role decrypt, through Secrets Manager
  # checkov:skip=CKV2_AWS_57:Requirement: Phase 3 plan step 1.6 and ADR 3007 set an AUTH token generated fresh on every demo-up in place of a rotation job. Scope: the token of this replication group only, read only by the External Secrets role through alias/rl-aws-secrets (step 1.6 decision 7: B). Controls: an ephemeral 64-character value never in state, written write-only, destroyed with the demo stack at every demo-down
  name        = local.token_secret_name
  description = "The AUTH token of the Valkey replication group ${var.name}, new with every demo"
  kms_key_id  = var.secrets_kms_key_arn
  # Created and destroyed with the demo stack: a recovery window would keep the
  # name taken at the next demo-up
  recovery_window_in_days = 0
  tags                    = var.tags
}

resource "aws_secretsmanager_secret_version" "token" {
  secret_id                = aws_secretsmanager_secret.token.id
  secret_string_wo         = ephemeral.random_password.token.result
  secret_string_wo_version = 1
}

resource "aws_elasticache_subnet_group" "this" {
  name       = var.name
  subnet_ids = var.private_subnet_ids
  tags       = var.tags
}

resource "aws_security_group" "this" {
  name        = "rl-${var.region_site_code}-valkey"
  description = "Valkey ${var.name}: from the EKS pods only"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "rl-${var.region_site_code}-valkey" })
}

resource "aws_vpc_security_group_ingress_rule" "from_clients" {
  for_each = toset(var.client_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "Valkey over TLS from the EKS pods"
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
  referenced_security_group_id = each.value
}

resource "aws_elasticache_replication_group" "this" {
  # checkov:skip=CKV_AWS_31:Not a deviation: the check reads only auth_token, not the write-only auth_token_wo this group uses. Requirement: Phase 3 plan step 1.6 sets TLS in transit and an AUTH token; both are set (transit_encryption_mode required, auth_token_wo from an ephemeral value), with Valkey reached only from the EKS pods security groups
  replication_group_id = var.name
  description          = "aws.russetleaf.dev object cache"
  engine               = "valkey"
  engine_version       = var.engine_version
  node_type            = var.node_type
  port                 = 6379

  num_cache_clusters         = 2
  automatic_failover_enabled = true
  multi_az_enabled           = true

  subnet_group_name  = aws_elasticache_subnet_group.this.name
  security_group_ids = [aws_security_group.this.id]

  transit_encryption_enabled = true
  transit_encryption_mode    = "required"
  at_rest_encryption_enabled = true
  kms_key_id                 = var.kms_key_arn

  auth_token_wo         = ephemeral.random_password.token.result
  auth_token_wo_version = 1

  # A cache: nothing to keep between demos
  snapshot_retention_limit   = 0
  auto_minor_version_upgrade = true
  apply_immediately          = true

  tags = var.tags
}
