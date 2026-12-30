# The demo stack's root module, checked on a plan with a mocked AWS provider, so the
# test needs no credentials, no state and no passphrase (Phase 3 step 1.3). The
# vpc-network module's own settings are checked by its test; this checks what the root
# adds: the allow-list read from dns-allowed-domains.txt, the outputs later steps read,
# and the variables that come from outside the repo. The IDs and ARNs below
# are made up.

mock_provider "aws" {
  # A mocked Region would be a random string; the endpoint service names are built
  # from it
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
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
