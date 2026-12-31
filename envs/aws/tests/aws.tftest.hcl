# The demo stack's root module, checked on a plan with a mocked AWS provider, so the
# test needs no credentials, no state and no passphrase (Phase 3 steps 1.3 and 1.6).
# The modules' own settings are checked by their tests; this checks what the root
# adds: the allow-list read from dns-allowed-domains.txt, the keys and IDs it passes
# to the database and cache modules, the outputs later steps read, and the variables
# that come from outside the repo. The IDs and ARNs below are made up.

mock_provider "aws" {
  # A mocked Region would be a random string; the endpoint service names are built
  # from it
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "888888888888"
    }
  }

  # A mocked policy document would be a random string, which IAM refuses as JSON
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  # Zone IDs in which RDS Proxy runs; the run "proxy_zone_refused" overrides one
  mock_data "aws_availability_zone" {
    defaults = {
      zone_id = "use1-az1"
    }
  }

  # No final snapshot by default: the instance starts empty
  mock_data "aws_resourcegroupstaggingapi_resources" {
    defaults = {
      resource_tag_mapping_list = []
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::888888888888:role/mocked"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:888888888888:secret:mocked-AbCdEf"
    }
  }

  mock_resource "aws_db_proxy" {
    defaults = {
      arn = "arn:aws:rds:us-east-1:888888888888:db-proxy:prx-0123456789abcdef0"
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
      master_user_secret = [{ kms_key_id = "", secret_arn = "arn:aws:secretsmanager:us-east-1:888888888888:secret:rds-mocked", secret_status = "active" }]
    }
  }
}

# envs/aws-edge's outputs, read from its state (step 1.2): the RDS key and the
# secrets key
override_data {
  target = data.terraform_remote_state.edge
  values = {
    outputs = {
      rds_kms_key_arn     = "arn:aws:kms:us-east-1:888888888888:key/00000000-0000-0000-0000-000000000000"
      secrets_kms_key_arn = "arn:aws:kms:us-east-1:888888888888:key/11111111-1111-1111-1111-111111111111"
    }
  }
}

variables {
  state_passphrase       = "0123456789012345678901234567890123456789012345678901234567890123"
  aws_account_id         = "888888888888"
  log_archive_bucket_arn = "arn:aws:s3:::rl-org-network-logs-abcd1234"
  dns_firewall_managed_threat_list_ids = {
    AWSManagedDomainsMalwareDomainList       = "rslvr-fdl-malware000000000"
    AWSManagedDomainsBotnetCommandandControl = "rslvr-fdl-botnet0000000000"
  }
  # The spike decides (step 1.6 decision 2, A); both answers are tested below
  rds_proxy_auth_scheme = "IAM_AUTH"
}

# The mocked provider returns the names AWS gives its managed domain lists, so the
# module's check that each ID is the list it is meant to be passes
override_data {
  target = module.network.data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsMalwareDomainList"]
  values = {
    name = "AWSManagedDomainsMalwareDomainList"
  }
}

override_data {
  target = module.network.data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsBotnetCommandandControl"]
  values = {
    name = "AWSManagedDomainsBotnetCommandandControl"
  }
}

run "network" {
  command = plan

  assert {
    condition     = module.network.vpc_cidr_block == "10.30.0.0/16" && length(module.network.private_subnet_ids) == 3 && length(module.network.public_subnet_ids) == 3
    error_message = "The demo VPC is 10.30.0.0/16 with a public and a private subnet in each of three zones (step 1.3 spec, Addressing)."
  }

  assert {
    condition     = length(module.network.nat_gateway_ids) == 3
    error_message = "Three zonal NAT gateways (step 1.3 decision 1, B)."
  }

  assert {
    condition     = length(output.private_subnet_ids) == 3 && length(output.public_subnet_ids) == 3 && output.vpc_id == module.network.vpc_id
    error_message = "The root passes the network's IDs on for the later steps."
  }
}

run "allow_list_file" {
  command = plan

  assert {
    condition     = length(local.dns_allowed_domains) == 17 && contains(local.dns_allowed_domains, "ghcr.io.") && contains(local.dns_allowed_domains, "*.us-east-1.amazonaws.com.")
    error_message = "The allow-list file's 17 names are read, comments and blank lines skipped."
  }

  assert {
    condition     = alltrue([for d in local.dns_allowed_domains : endswith(d, ".") && !startswith(d, "#") && trimspace(d) == d])
    error_message = "Every name is trimmed and ends with a dot; no comment is read as a name."
  }

  assert {
    condition     = length(distinct(local.dns_allowed_domains)) == length(local.dns_allowed_domains)
    error_message = "No name is listed twice."
  }
}

run "alert_mode_first" {
  command = plan

  assert {
    condition     = var.dns_firewall_mode == "ALERT"
    error_message = "The first demo runs DNS Firewall in ALERT mode (plan step 1.3); BLOCK follows once the query logs show the list is complete."
  }
}

run "block_mode" {
  command = plan

  variables {
    dns_firewall_mode = "BLOCK"
  }

  assert {
    condition     = var.dns_firewall_mode == "BLOCK"
    error_message = "BLOCK is accepted."
  }
}

run "bad_mode" {
  command = plan

  variables {
    dns_firewall_mode = "DROP"
  }

  expect_failures = [var.dns_firewall_mode]
}

run "bad_bucket" {
  command = plan

  variables {
    log_archive_bucket_arn = "rl-org-network-logs-abcd1234"
  }

  expect_failures = [var.log_archive_bucket_arn]
}

# Phase 3 step 1.6: the database and the cache, with the answers of the step 1.6 spec

run "database" {
  command = plan

  assert {
    condition     = module.database.instance_identifier == "rl-aws-wordpress" && module.database.final_snapshot_prefix == "rl-aws-wordpress-final"
    error_message = "The instance and its final snapshots take decision 1's names (A): rl-aws-wordpress, rl-aws-wordpress-final-<time>."
  }

  assert {
    condition     = module.database.restored_from_snapshot == null
    error_message = "With no final snapshot, the instance starts empty."
  }

  assert {
    condition     = local.rds_kms_key_arn == "arn:aws:kms:us-east-1:888888888888:key/00000000-0000-0000-0000-000000000000" && local.secrets_kms_key_arn == "arn:aws:kms:us-east-1:888888888888:key/11111111-1111-1111-1111-111111111111"
    error_message = "The keys come from envs/aws-edge's state: alias/rl-aws-rds and alias/rl-aws-secrets."
  }

  assert {
    condition     = local.guardduty_rds_login_monitoring && startswith(local.mariadb_engine_version, "11.4.") && tonumber(split(".", local.mariadb_engine_version)[2]) >= 10
    error_message = "GuardDuty RDS Protection's login monitoring is on (decision 3, A), so the engine is 11.4.10 or later."
  }

  assert {
    condition     = module.database.app_secret_arn == null
    error_message = "Under IAM_AUTH (decision 2, A, once the spike passes) the proxy has no wordpress secret."
  }

  assert {
    condition     = output.db_proxy_endpoint == module.database.proxy_endpoint && output.db_master_user_secret_arn == module.database.master_user_secret_arn && output.db_proxy_resource_id == module.database.proxy_resource_id
    error_message = "The root passes the proxy's endpoint and resource ID and the master secret on for steps 1.7 and 3.1."
  }

  assert {
    condition     = output.db_instance_address == module.database.instance_address
    error_message = "The root passes the instance's address on for step 3.1's db-setup Job, which connects straight to it (decision 8, B)."
  }
}

run "database_secrets_fallback" {
  command = plan

  variables {
    rds_proxy_auth_scheme = "SECRETS"
  }

  assert {
    condition     = module.database.app_secret_arn != null
    error_message = "Under SECRETS (the spike's fail branch) the proxy reads the wordpress secret."
  }
}

run "database_bad_scheme" {
  command = plan

  variables {
    rds_proxy_auth_scheme = "PASSWORD"
  }

  expect_failures = [var.rds_proxy_auth_scheme]
}

run "database_restores_newest_final_snapshot" {
  command = plan

  override_data {
    target = module.database.data.aws_resourcegroupstaggingapi_resources.snapshots
    values = {
      resource_tag_mapping_list = [
        { resource_arn = "arn:aws:rds:us-east-1:888888888888:snapshot:rl-aws-wordpress-final-20261227t150000z", compliance_details = [], tags = {} },
        { resource_arn = "arn:aws:rds:us-east-1:888888888888:snapshot:rl-aws-wordpress-final-20270103t140000z", compliance_details = [], tags = {} },
        { resource_arn = "arn:aws:rds:us-east-1:888888888888:snapshot:rl-aws-wordpress-test-final-20270104t140000z", compliance_details = [], tags = {} },
      ]
    }
  }

  assert {
    condition     = module.database.restored_from_snapshot == "rl-aws-wordpress-final-20270103t140000z"
    error_message = "The newest final snapshot matching rl-aws-wordpress-final-* is restored; a spike's snapshot is not."
  }
}

run "cache" {
  command = plan

  assert {
    condition     = local.valkey_engine_version == "9.2"
    error_message = "Valkey on the latest engine on ElastiCache's node-based clusters; the module's own test checks its name (decision 1, A) and its keys."
  }

  assert {
    condition     = output.valkey_token_secret_arn == module.cache.token_secret_arn && output.valkey_primary_endpoint == module.cache.primary_endpoint
    error_message = "The root passes the cache's endpoint and token secret on for steps 1.7 and 3.1."
  }
}

run "database_and_cache_clients" {
  command = plan

  assert {
    condition     = local.database_client_security_group_ids == []
    error_message = "Until step 1.4's cluster is in this root, no security group reaches the proxy, the instance or Valkey."
  }
}

run "proxy_zone_refused" {
  command = plan

  override_data {
    target = data.aws_availability_zone.private["us-east-1b"]
    values = {
      zone_id = "use1-az3"
    }
  }

  expect_failures = [data.aws_availability_zone.private["us-east-1b"]]
}
