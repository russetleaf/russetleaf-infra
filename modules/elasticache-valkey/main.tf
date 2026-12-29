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
  # Pending the operator (a brief is being written): whether the secret keeps the
  # AWS managed key aws/secretsmanager, as built, or takes a customer-managed key
  # checkov:skip=CKV_AWS_149:Pending the operator: built with the AWS managed key aws/secretsmanager, as envs/onprem's cluster secrets (ADR 1050), until the key brief is answered; reads are limited by IAM to External Secrets' role
  # checkov:skip=CKV2_AWS_57:The token is new with every demo stack (Phase 3 plan step 1.6), which replaces a rotation function
  name        = local.token_secret_name
  description = "The AUTH token of the Valkey replication group ${var.name}, new with every demo"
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
  # checkov:skip=CKV_AWS_191:The key at rest is var.kms_key_arn, pending the operator; null uses ElastiCache's AWS-owned key, and the cache holds only objects WordPress rebuilds
  # checkov:skip=CKV_AWS_31:TLS is required in transit and the AUTH token is set through the write-only auth_token_wo, which the check does not read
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
