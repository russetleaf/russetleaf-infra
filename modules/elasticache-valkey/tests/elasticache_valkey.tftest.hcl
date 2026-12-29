# The elasticache-valkey module's settings, checked on a plan with a mocked AWS
# provider, so the test needs no credentials (Phase 3 plan step 1.6). The name is
# the input's default, the step 1.6 spec's decision 1 (decided 2026-12-29: A), so
# the tests do not set it.

mock_provider "aws" {
  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:mocked-AbCdEf"
    }
  }
}

variables {
  engine_version            = "8.1"
  kms_key_arn               = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  secrets_kms_key_arn       = "arn:aws:kms:us-east-1:111111111111:key/11111111-1111-1111-1111-111111111111"
  vpc_id                    = "vpc-0123456789abcdef0"
  private_subnet_ids        = ["subnet-aaaa", "subnet-bbbb", "subnet-cccc"]
  client_security_group_ids = ["sg-0eks0cluster0000"]
}

run "replication_group" {
  command = plan

  assert {
    condition     = aws_elasticache_replication_group.this.replication_group_id == "rl-aws-valkey" && aws_elasticache_replication_group.this.engine == "valkey"
    error_message = "Valkey, named by decision 1."
  }

  assert {
    condition     = aws_elasticache_subnet_group.this.name == "rl-aws-valkey"
    error_message = "The subnet group takes the replication group's name, rl-aws-<purpose> (decision 1)."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.num_cache_clusters == 2 && aws_elasticache_replication_group.this.multi_az_enabled && aws_elasticache_replication_group.this.automatic_failover_enabled
    error_message = "A primary and a replica, Multi-AZ."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.transit_encryption_enabled && aws_elasticache_replication_group.this.transit_encryption_mode == "required" && aws_elasticache_replication_group.this.at_rest_encryption_enabled == "true"
    error_message = "TLS required in transit; encrypted at rest."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.kms_key_id == var.kms_key_arn
    error_message = "Encrypted at rest with the RDS key alias/rl-aws-rds (step 1.6 spec decision 6, decided 2026-12-29: B)."
  }

  assert {
    condition     = aws_elasticache_replication_group.this.auth_token == null && aws_elasticache_replication_group.this.auth_token_wo_version == 1
    error_message = "The token is written only through the write-only argument."
  }
}

run "token_secret" {
  command = plan

  assert {
    condition     = aws_secretsmanager_secret.token.name == "rl/aws/wordpress/valkey-auth" && aws_secretsmanager_secret.token.recovery_window_in_days == 0
    error_message = "The token's secret follows the naming standard and is deleted at once with the stack."
  }

  assert {
    condition     = aws_secretsmanager_secret.token.kms_key_id == var.secrets_kms_key_arn
    error_message = "The token's secret is encrypted with the demo stack's secrets key alias/rl-aws-secrets (step 1.6 decision 7: B)."
  }

  assert {
    condition     = aws_secretsmanager_secret_version.token.secret_string == null && aws_secretsmanager_secret_version.token.secret_string_wo_version == 1
    error_message = "The token is never in state."
  }
}

run "security_group" {
  command = plan

  assert {
    condition     = aws_security_group.this.name == "rl-use1-valkey" && aws_vpc_security_group_ingress_rule.from_clients["sg-0eks0cluster0000"].from_port == 6379
    error_message = "EKS pods to Valkey on 6379 only."
  }
}

run "name_limits" {
  command = plan

  variables {
    name = "rl--Valkey"
  }

  expect_failures = [var.name]
}

run "key_required" {
  command = plan

  variables {
    kms_key_arn = null
  }

  expect_failures = [var.kms_key_arn]
}

run "key_is_a_kms_arn" {
  command = plan

  variables {
    kms_key_arn = "alias/rl-aws-rds"
  }

  expect_failures = [var.kms_key_arn]
}

run "secrets_key_required" {
  command = plan

  variables {
    secrets_kms_key_arn = null
  }

  expect_failures = [var.secrets_kms_key_arn]
}
