# The rds-mariadb module's settings and restore logic, checked on a plan with a
# mocked AWS provider, so the test needs no credentials (Phase 3 plan step 1.6).
# The names are the inputs' defaults, the step 1.6 spec's decision 1 (decided
# 2026-12-29: A), so the tests set neither.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  # A mocked policy document would be a random string, which IAM refuses as JSON
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  # No snapshots by default: the instance starts empty
  mock_data "aws_resourcegroupstaggingapi_resources" {
    defaults = {
      resource_tag_mapping_list = []
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:mocked-AbCdEf"
    }
  }

  mock_resource "aws_db_proxy" {
    defaults = {
      arn = "arn:aws:rds:us-east-1:111111111111:db-proxy:prx-0123456789abcdef0"
    }
  }

  # RDS Proxy's default target group is always named "default"
  mock_resource "aws_db_proxy_default_target_group" {
    defaults = {
      name = "default"
    }
  }

  mock_resource "aws_db_instance" {
    defaults = {
      resource_id        = "db-ABCDEFGHIJKLMNOPQRSTUVWXYZ"
      master_user_secret = [{ kms_key_id = "", secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds-mocked", secret_status = "active" }]
    }
  }
}

variables {
  proxy_auth_scheme              = "IAM_AUTH"
  guardduty_rds_login_monitoring = true
  kms_key_arn                    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  secrets_kms_key_arn            = "arn:aws:kms:us-east-1:111111111111:key/11111111-1111-1111-1111-111111111111"
  vpc_id                         = "vpc-0123456789abcdef0"
  private_subnet_ids             = ["subnet-aaaa", "subnet-bbbb", "subnet-cccc"]
  client_security_group_ids      = ["sg-0eks0cluster0000"]
}

run "instance" {
  command = plan

  assert {
    condition     = aws_db_instance.this.identifier == "rl-aws-wordpress" && aws_db_instance.this.engine == "mariadb" && startswith(aws_db_instance.this.engine_version, "11.4.")
    error_message = "MariaDB 11.4, named by decision 1."
  }

  assert {
    condition     = aws_db_proxy.this.name == "rl-aws-wordpress" && aws_db_subnet_group.this.name == "rl-aws-wordpress" && aws_db_parameter_group.this.name == "rl-aws-wordpress"
    error_message = "The proxy, the subnet group and the parameter group take the instance's name, rl-aws-<purpose> (decision 1)."
  }

  assert {
    condition     = aws_db_instance.this.multi_az && aws_db_instance.this.instance_class == "db.t4g.medium" && !aws_db_instance.this.publicly_accessible
    error_message = "Multi-AZ db.t4g.medium in the private subnets."
  }

  assert {
    condition     = aws_db_instance.this.manage_master_user_password && aws_db_instance.this.password == null
    error_message = "The master password exists only in Secrets Manager."
  }

  assert {
    condition     = aws_db_instance.this.master_user_secret_kms_key_id == var.secrets_kms_key_arn
    error_message = "The master secret RDS manages is encrypted with the demo stack's secrets key alias/rl-aws-secrets (step 1.6 decision 7: B), not aws/secretsmanager."
  }

  assert {
    condition     = aws_db_instance.this.storage_encrypted && aws_db_instance.this.kms_key_id == var.kms_key_arn && aws_db_instance.this.performance_insights_kms_key_id == var.kms_key_arn
    error_message = "Storage and Database Insights use the customer-managed RDS key (ADR 1043)."
  }

  assert {
    condition     = aws_db_instance.this.backup_retention_period == 7 && aws_db_instance.this.database_insights_mode == "standard"
    error_message = "Backups for 7 days; Database Insights in Standard mode."
  }

  assert {
    condition     = !aws_db_instance.this.deletion_protection && !aws_db_instance.this.skip_final_snapshot && aws_db_instance.this.copy_tags_to_snapshot
    error_message = "A final snapshot, with the instance's tags, on every destroy."
  }

  assert {
    condition     = can(regex("^rl-aws-wordpress-final-[0-9]{8}t[0-9]{6}z$", aws_db_instance.this.final_snapshot_identifier))
    error_message = "The final snapshot is <instance>-final-<yyyymmddthhmmssz> in lower case (decision 1)."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "require_secure_transport"]) == "1" && one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "tls_version"]) == "TLSv1.2,TLSv1.3"
    error_message = "TLS 1.2 or later is required on every connection (ADR 1043)."
  }
}

run "no_snapshot_starts_empty" {
  command = plan

  assert {
    # The mocked provider fills an attribute left null with a random value, so the
    # module's choice is read from its output
    condition     = output.restored_from_snapshot == null
    error_message = "With no final snapshot, the instance starts empty."
  }
}

run "restores_newest_final_snapshot" {
  command = plan

  override_data {
    target = data.aws_resourcegroupstaggingapi_resources.snapshots
    values = {
      resource_tag_mapping_list = [
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-wordpress-final-20261227t150000z", tags = {}, compliance_details = [] },
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-wordpress-final-20270103t090000z", tags = {}, compliance_details = [] },
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-wordpress-final-20261120t080000z", tags = {}, compliance_details = [] },
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-wordpress-manual-20280101t000000z", tags = {}, compliance_details = [] },
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-other-final-20280101t000000z", tags = {}, compliance_details = [] },
      ]
    }
  }

  assert {
    condition     = aws_db_instance.this.snapshot_identifier == "rl-aws-wordpress-final-20270103t090000z"
    error_message = "The newest final snapshot that matches the pattern is restored; other names are ignored."
  }
}

run "restore_off_for_the_spike" {
  command = plan

  variables {
    restore_from_final_snapshot = false
    multi_az                    = false
  }

  override_data {
    target = data.aws_resourcegroupstaggingapi_resources.snapshots
    values = {
      resource_tag_mapping_list = [
        { resource_arn = "arn:aws:rds:us-east-1:111111111111:snapshot:rl-aws-wordpress-final-20261227t150000z", tags = {}, compliance_details = [] },
      ]
    }
  }

  assert {
    condition     = output.restored_from_snapshot == null && !aws_db_instance.this.multi_az
    error_message = "The spike starts empty, single-AZ."
  }
}

run "proxy_end_to_end_iam" {
  command = plan

  assert {
    condition     = aws_db_proxy.this.engine_family == "MYSQL" && aws_db_proxy.this.require_tls && aws_db_proxy.this.default_auth_scheme == "IAM_AUTH"
    error_message = "Under IAM_AUTH, the proxy requires TLS and uses IAM end to end (decision 2 A)."
  }

  assert {
    condition     = length(aws_db_proxy.this.auth) == 0 && length(aws_secretsmanager_secret.app) == 0 && aws_db_instance.this.iam_database_authentication_enabled
    error_message = "Under IAM_AUTH, no secret and no auth entry; IAM database authentication is on."
  }

  assert {
    condition     = aws_iam_role.proxy.name == "rl-aws-rds-proxy-wordpress"
    error_message = "The proxy role follows the naming standard's IAM row."
  }
}

run "proxy_with_secret" {
  command = plan

  variables {
    proxy_auth_scheme                          = "SECRETS"
    secrets_manager_endpoint_security_group_id = "sg-0endpoints000000"
  }

  assert {
    condition     = aws_vpc_security_group_egress_rule.proxy_to_secrets_manager[0].from_port == 443 && aws_vpc_security_group_egress_rule.proxy_to_secrets_manager[0].to_port == 443 && aws_vpc_security_group_egress_rule.proxy_to_secrets_manager[0].referenced_security_group_id == "sg-0endpoints000000"
    error_message = "Under SECRETS, the proxy reaches the Secrets Manager endpoint on 443 only."
  }

  assert {
    condition     = aws_db_proxy.this.default_auth_scheme == "NONE" && one(aws_db_proxy.this.auth).iam_auth == "REQUIRED" && one(aws_db_proxy.this.auth).auth_scheme == "SECRETS" && one(aws_db_proxy.this.auth).username == "wordpress"
    error_message = "Under SECRETS, clients still need IAM tokens; the proxy uses the secret to the database."
  }

  assert {
    condition     = aws_secretsmanager_secret.app[0].name == "rl/aws/wordpress/db-wordpress" && aws_secretsmanager_secret.app[0].recovery_window_in_days == 0
    error_message = "The secret follows the naming standard and is deleted at once with the stack."
  }

  assert {
    condition     = aws_secretsmanager_secret.app[0].kms_key_id == var.secrets_kms_key_arn
    error_message = "The wordpress secret is encrypted with the demo stack's secrets key alias/rl-aws-secrets (step 1.6 decision 7: B)."
  }

  assert {
    condition     = local.proxy_reads_secrets_key
    error_message = "Under SECRETS, the proxy's role gets kms:Decrypt on the secrets key through Secrets Manager."
  }

  assert {
    condition     = aws_secretsmanager_secret_version.app[0].secret_string == null && aws_secretsmanager_secret_version.app[0].secret_string_wo_version == 1
    error_message = "The password is written only through the write-only argument, never into state."
  }

  assert {
    condition     = !aws_db_instance.this.iam_database_authentication_enabled && length(aws_secretsmanager_secret_rotation.app) == 0
    error_message = "No IAM database authentication on the instance; no rotation without a function."
  }
}

run "security_groups" {
  command = plan

  assert {
    condition     = aws_vpc_security_group_ingress_rule.proxy_from_clients["sg-0eks0cluster0000"].from_port == 3306 && aws_vpc_security_group_ingress_rule.db_from_proxy.from_port == 3306
    error_message = "EKS pods to the proxy, the proxy to the instance, on 3306 only."
  }

  # Spec decision 8 (B): the db-setup Job reaches the instance straight from the
  # pods, from the same source as the proxy's rule, on 3306 only
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.db_from_clients) == 1 && aws_vpc_security_group_ingress_rule.db_from_clients["sg-0eks0cluster0000"].referenced_security_group_id == "sg-0eks0cluster0000" && aws_vpc_security_group_ingress_rule.db_from_clients["sg-0eks0cluster0000"].from_port == 3306 && aws_vpc_security_group_ingress_rule.db_from_clients["sg-0eks0cluster0000"].to_port == 3306 && aws_vpc_security_group_ingress_rule.db_from_clients["sg-0eks0cluster0000"].ip_protocol == "tcp"
    error_message = "EKS pods to the instance (the db-setup Job, decision 8), on 3306 only, from the proxy's client groups."
  }

  assert {
    condition     = aws_security_group.proxy.name == "rl-use1-db-proxy" && aws_security_group.db.name == "rl-use1-db"
    error_message = "Security groups take the Region site code (naming standard)."
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.proxy_to_secrets_manager) == 0
    error_message = "Under IAM_AUTH, the proxy has no secret and no rule to Secrets Manager."
  }
}

run "proxy_end_to_end_iam_needs_no_key" {
  command = plan

  assert {
    condition     = !local.proxy_reads_secrets_key
    error_message = "Under IAM_AUTH the proxy reads no secret, so its role gets no key permission."
  }
}

run "secrets_key_required" {
  command = plan

  variables {
    secrets_kms_key_arn = null
  }

  expect_failures = [var.secrets_kms_key_arn]
}

run "secrets_needs_endpoint_group" {
  command = plan

  variables {
    proxy_auth_scheme = "SECRETS"
  }

  expect_failures = [aws_db_proxy.this]
}

run "guardduty_needs_11_4_10" {
  command = plan

  variables {
    engine_version = "11.4.9"
  }

  expect_failures = [aws_db_instance.this]
}

run "guardduty_off_allows_older_release" {
  command = plan

  variables {
    engine_version                 = "11.4.9"
    guardduty_rds_login_monitoring = false
  }

  assert {
    condition     = aws_db_instance.this.engine_version == "11.4.9"
    error_message = "Without RDS Protection, any 11.4 release is allowed."
  }
}

run "name_limits" {
  command = plan

  variables {
    name                  = "RL--aws-"
    final_snapshot_prefix = "rl-aws-wordpress-final-"
  }

  expect_failures = [var.name, var.final_snapshot_prefix]
}
