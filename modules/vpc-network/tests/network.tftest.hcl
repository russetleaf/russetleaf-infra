# The vpc-network module's settings, checked on a plan with a mocked AWS provider, so the
# test needs no credentials (Phase 3 plan step 1.3)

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
  log_archive_bucket_arn = "arn:aws:s3:::rl-logs-archive-abcd1234"
  dns_firewall_managed_threat_list_ids = {
    AWSManagedDomainsMalwareDomainList       = "rslvr-fdl-malware000000000"
    AWSManagedDomainsBotnetCommandandControl = "rslvr-fdl-botnet0000000000"
  }
}

# The mocked provider returns the names AWS gives its managed domain lists, so the
# module's check that each ID is the list it is meant to be passes
override_data {
  target = data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsMalwareDomainList"]
  values = {
    name = "AWSManagedDomainsMalwareDomainList"
  }
}

override_data {
  target = data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsBotnetCommandandControl"]
  values = {
    name = "AWSManagedDomainsBotnetCommandandControl"
  }
}

run "defaults" {
  command = plan

  assert {
    condition     = length(aws_subnet.public) == 3 && length(aws_subnet.private) == 3 && length(distinct(aws_subnet.private[*].availability_zone)) == 3
    error_message = "The network has a public and a private subnet in each of three zones."
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 3 && length(aws_eip.nat) == 3 && aws_nat_gateway.this[0].tags["Name"] == "rl-use1-nat-a" && aws_nat_gateway.this[2].tags["Name"] == "rl-use1-nat-c"
    error_message = "One NAT Gateway and Elastic IP in each of the three zones (step 1.3 decision 1, B)."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : !s.map_public_ip_on_launch])
    error_message = "Public subnets must not give instances public addresses."
  }

  assert {
    condition     = aws_vpc.this.tags["Name"] == "rl-use1-vpc" && aws_subnet.private[0].tags["Name"] == "rl-use1-private-a" && aws_subnet.public[2].tags["Name"] == "rl-use1-public-c"
    error_message = "Names follow rl-<Region site code>-<purpose> (naming standard)."
  }

  assert {
    condition     = aws_subnet.private[0].cidr_block == "10.30.0.0/20" && aws_subnet.private[2].cidr_block == "10.30.32.0/20" && aws_subnet.public[0].cidr_block == "10.30.48.0/24" && aws_subnet.public[2].cidr_block == "10.30.50.0/24"
    error_message = "Private subnets are /20s from the start of the range and public subnets /24s right after them (step 1.3 spec)."
  }

  assert {
    condition     = aws_vpc_endpoint.s3.tags["Name"] == "rl-use1-s3" && aws_vpc_endpoint.interface["sts"].tags["Name"] == "rl-use1-sts" && aws_route53_resolver_firewall_rule_group.this.name == "rl-aws-dns-allow" && aws_route53_resolver_firewall_domain_list.all.name == "rl-aws-dns-block-all" && aws_route53_resolver_query_log_config.this.name == "rl-aws-resolver-queries"
    error_message = "Endpoint, DNS Firewall and query-log names follow the step 1.3 spec."
  }

  assert {
    condition     = length(aws_default_security_group.this.ingress) == 0 && length(aws_default_security_group.this.egress) == 0
    error_message = "The default security group must have no rules."
  }

  assert {
    condition     = aws_vpc_endpoint.s3.vpc_endpoint_type == "Gateway" && aws_vpc_endpoint.s3.service_name == "com.amazonaws.us-east-1.s3"
    error_message = "S3 is reached through a gateway endpoint."
  }

  assert {
    condition     = toset(keys(aws_vpc_endpoint.interface)) == toset(["secretsmanager", "sqs", "sts"]) && alltrue([for e in aws_vpc_endpoint.interface : e.vpc_endpoint_type == "Interface" && e.private_dns_enabled])
    error_message = "STS, SQS and Secrets Manager are reached through interface endpoints with private DNS; EKS Auth is off until the step 1.3 spec's pending decision on it is answered."
  }

  assert {
    condition     = aws_vpc_endpoint.interface["sts"].service_name == "com.amazonaws.us-east-1.sts"
    error_message = "Interface endpoint service names are built from the Region."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.endpoints_https.from_port == 443 && aws_vpc_security_group_ingress_rule.endpoints_https.to_port == 443 && aws_vpc_security_group_ingress_rule.endpoints_https.cidr_ipv4 == "10.30.0.0/16"
    error_message = "The endpoints accept HTTPS from the VPC only."
  }
}

run "eks_auth_endpoint_when_added" {
  # The EKS Auth endpoint is pending the operator (step 1.3 spec, the pending decision
  # on the eks-auth interface endpoint): off by default, built when added here
  command = plan

  variables {
    interface_endpoint_services = ["eks-auth", "secretsmanager", "sqs", "sts"]
  }

  assert {
    condition     = aws_vpc_endpoint.interface["eks-auth"].service_name == "com.amazonaws.us-east-1.eks-auth" && aws_vpc_endpoint.interface["eks-auth"].tags["Name"] == "rl-use1-eks-auth"
    error_message = "The EKS Auth endpoint, for EKS Pod Identity from the private subnets, is named rl-use1-eks-auth."
  }
}

run "discovery_tags" {
  command = plan

  assert {
    condition     = alltrue([for s in aws_subnet.public : s.tags["kubernetes.io/role/elb"] == "1"])
    error_message = "Public subnets carry the Load Balancer Controller's internet-facing tag."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.private : s.tags["kubernetes.io/role/internal-elb"] == "1" && s.tags["karpenter.sh/discovery"] == "rl-use1"])
    error_message = "Private subnets carry the internal load balancer tag and Karpenter's discovery tag."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : !contains(keys(s.tags), "karpenter.sh/discovery")])
    error_message = "Karpenter must not launch nodes in the public subnets."
  }
}

run "logs_to_log_archive" {
  command = plan

  assert {
    condition     = aws_flow_log.this.traffic_type == "ALL" && aws_flow_log.this.log_destination_type == "s3" && aws_flow_log.this.log_destination == "arn:aws:s3:::rl-logs-archive-abcd1234/vpc-flow-logs/"
    error_message = "Flow logs of all traffic go to the Log Archive bucket."
  }

  assert {
    condition     = aws_flow_log.this.max_aggregation_interval == 60
    error_message = "Flow logs aggregate over 60 seconds by default."
  }

  assert {
    condition     = aws_route53_resolver_query_log_config.this.destination_arn == "arn:aws:s3:::rl-logs-archive-abcd1234/resolver-query-logs"
    error_message = "Resolver query logs go to the Log Archive bucket."
  }
}

run "dns_firewall_alert_by_default" {
  command = plan

  assert {
    condition     = aws_route53_resolver_firewall_rule.allow.action == "ALLOW" && aws_route53_resolver_firewall_rule.allow.priority < aws_route53_resolver_firewall_rule.others.priority
    error_message = "The allow-list is evaluated before the catch-all rule."
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule.others.action == "ALERT" && aws_route53_resolver_firewall_rule.others.block_response == null
    error_message = "The catch-all rule alerts by default."
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_firewall_rule.managed)) == toset(["AWSManagedDomainsMalwareDomainList", "AWSManagedDomainsBotnetCommandandControl"]) && alltrue([for r in aws_route53_resolver_firewall_rule.managed : r.priority < aws_route53_resolver_firewall_rule.allow.priority])
    error_message = "AWS's managed malware and botnet lists are blocked by rules above the allow-list (step 1.3 decision 5, C)."
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule.managed["AWSManagedDomainsMalwareDomainList"].firewall_domain_list_id == "rslvr-fdl-malware000000000" && aws_route53_resolver_firewall_rule.managed["AWSManagedDomainsBotnetCommandandControl"].firewall_domain_list_id == "rslvr-fdl-botnet0000000000"
    error_message = "Each managed-list rule uses the ID given for its list."
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule.managed["AWSManagedDomainsMalwareDomainList"].name == "rl-aws-dns-block-malware" && aws_route53_resolver_firewall_rule.managed["AWSManagedDomainsBotnetCommandandControl"].name == "rl-aws-dns-block-botnet"
    error_message = "The managed-list rules are named rl-aws-dns-block-malware and rl-aws-dns-block-botnet."
  }

  assert {
    condition     = alltrue([for r in aws_route53_resolver_firewall_rule.managed : r.action == "ALERT" && r.block_response == null && r.firewall_rule_group_id == aws_route53_resolver_firewall_rule_group.this.id])
    error_message = "The managed-list rules take the catch-all rule's mode, alerting in the first demo, in the VPC's rule group (option B, as built while the step 1.3 spec's pending decision 1 of 10 of 2026-12-29 waits on the operator)."
  }

  assert {
    condition     = contains(aws_route53_resolver_firewall_domain_list.allowed.domains, "*.us-east-1.amazonaws.com.") && contains(aws_route53_resolver_firewall_domain_list.allowed.domains, "ghcr.io.")
    error_message = "The allow-list includes the Region's AWS endpoints and GHCR."
  }

  assert {
    condition     = !contains(aws_route53_resolver_firewall_domain_list.allowed.domains, "*.amazonaws.com.") && !contains(aws_route53_resolver_firewall_domain_list.allowed.domains, "*.githubusercontent.com.") && !contains(aws_route53_resolver_firewall_domain_list.allowed.domains, "*.googleapis.com.")
    error_message = "The allow-list names services, not whole providers' domains."
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule_group_association.this.mutation_protection == "DISABLED"
    error_message = "Mutation protection is off by default, so the demo's destroy can remove the association."
  }

  assert {
    condition     = aws_route53_resolver_firewall_domain_list.all.domains == toset(["*"])
    error_message = "The catch-all list matches every domain."
  }

  assert {
    condition     = aws_route53_resolver_firewall_config.this.firewall_fail_open == "DISABLED"
    error_message = "DNS Firewall fails closed."
  }
}

run "dns_firewall_block" {
  command = plan

  variables {
    dns_firewall_mode = "BLOCK"
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule.others.action == "BLOCK" && aws_route53_resolver_firewall_rule.others.block_response == "NODATA"
    error_message = "In BLOCK mode, lookups outside the allow-list get a NODATA answer."
  }

  assert {
    condition     = alltrue([for r in aws_route53_resolver_firewall_rule.managed : r.action == "BLOCK" && r.block_response == "NODATA"])
    error_message = "In BLOCK mode, lookups of names on AWS's managed malware and botnet lists get a NODATA answer."
  }
}

run "dns_firewall_and_flow_log_settings_follow_variables" {
  command = plan

  variables {
    dns_firewall_mode                = "BLOCK"
    dns_firewall_block_response      = "NXDOMAIN"
    dns_firewall_fail_open           = true
    dns_firewall_mutation_protection = true
    flow_log_aggregation_seconds     = 600
  }

  assert {
    condition     = aws_route53_resolver_firewall_rule.others.block_response == "NXDOMAIN" && aws_route53_resolver_firewall_config.this.firewall_fail_open == "ENABLED" && aws_route53_resolver_firewall_rule_group_association.this.mutation_protection == "ENABLED" && aws_flow_log.this.max_aggregation_interval == 600
    error_message = "The block response, fail-open, mutation protection and aggregation settings each follow their variable (decisions 2, 3 and 4 decided A, decision 6 decided B)."
  }
}

# Tags set outside OpenTofu (the demo workflow's DemoStartedAt, the incident runbook's
# ForensicHold) survive the next apply: the second run changes them in the
# configuration, and the plan keeps the applied values
run "outside_tags_kept_apply" {
  command = apply

  variables {
    tags = {
      DemoStartedAt = "2026-12-29T08:00:00Z"
      ForensicHold  = "false"
    }
  }
}

run "outside_tags_kept_plan" {
  command = plan

  variables {
    tags = {
      DemoStartedAt = "2026-12-29T09:00:00Z"
      ForensicHold  = "true"
    }
  }

  assert {
    condition     = aws_vpc.this.tags["DemoStartedAt"] == "2026-12-29T08:00:00Z" && aws_vpc.this.tags["ForensicHold"] == "false"
    error_message = "The VPC must ignore changes to its DemoStartedAt and ForensicHold tags."
  }
}

# Applied against the mocked provider, so the IDs are known: each zone's NAT Gateway
# sits in that zone's public subnet with that zone's Elastic IP, and each zone's
# private route table sends internet traffic to it
run "nat_per_zone_routes" {
  command = apply

  # The mocked provider gives every instance the same generated ID, so each zone's
  # gateway, Elastic IP and subnets get their own, or the checks below could not tell
  # the zones apart
  override_resource {
    target = aws_nat_gateway.this[0]
    values = { id = "nat-a" }
  }
  override_resource {
    target = aws_nat_gateway.this[1]
    values = { id = "nat-b" }
  }
  override_resource {
    target = aws_nat_gateway.this[2]
    values = { id = "nat-c" }
  }
  override_resource {
    target = aws_eip.nat[0]
    values = { id = "eipalloc-a" }
  }
  override_resource {
    target = aws_eip.nat[1]
    values = { id = "eipalloc-b" }
  }
  override_resource {
    target = aws_eip.nat[2]
    values = { id = "eipalloc-c" }
  }
  override_resource {
    target = aws_subnet.public[0]
    values = { id = "subnet-public-a" }
  }
  override_resource {
    target = aws_subnet.public[1]
    values = { id = "subnet-public-b" }
  }
  override_resource {
    target = aws_subnet.public[2]
    values = { id = "subnet-public-c" }
  }
  override_resource {
    target = aws_route_table.private[0]
    values = { id = "rtb-private-a" }
  }
  override_resource {
    target = aws_route_table.private[1]
    values = { id = "rtb-private-b" }
  }
  override_resource {
    target = aws_route_table.private[2]
    values = { id = "rtb-private-c" }
  }

  assert {
    condition     = alltrue([for i in range(3) : aws_nat_gateway.this[i].subnet_id == aws_subnet.public[i].id && aws_nat_gateway.this[i].allocation_id == aws_eip.nat[i].id])
    error_message = "Each zone's NAT Gateway is in that zone's public subnet, with its own Elastic IP."
  }

  assert {
    condition     = alltrue([for i in range(3) : aws_route.private_nat[i].route_table_id == aws_route_table.private[i].id && aws_route.private_nat[i].nat_gateway_id == aws_nat_gateway.this[i].id && aws_route.private_nat[i].destination_cidr_block == "0.0.0.0/0"])
    error_message = "Each zone's private route table sends internet traffic to its own zone's NAT Gateway."
  }

  assert {
    condition     = length(distinct(aws_route.private_nat[*].nat_gateway_id)) == 3
    error_message = "The three private route tables use three different NAT Gateways."
  }
}

run "dns_firewall_mode_invalid" {
  command = plan

  variables {
    dns_firewall_mode = "ALLOW"
  }

  expect_failures = [var.dns_firewall_mode]
}

run "bucket_arn_with_prefix_refused" {
  command = plan

  variables {
    log_archive_bucket_arn = "arn:aws:s3:::rl-logs-archive-abcd1234/prefix"
  }

  expect_failures = [var.log_archive_bucket_arn]
}

run "managed_threat_lists_off" {
  command = plan

  variables {
    dns_firewall_block_managed_threat_lists = false
    dns_firewall_managed_threat_list_ids    = {}
  }

  assert {
    condition     = length(aws_route53_resolver_firewall_rule.managed) == 0
    error_message = "With the managed lists turned off, no managed-list rule is made."
  }
}

run "managed_threat_list_ids_missing_refused" {
  command = plan

  variables {
    dns_firewall_managed_threat_list_ids = {
      AWSManagedDomainsMalwareDomainList = "rslvr-fdl-malware000000000"
    }
  }

  expect_failures = [var.dns_firewall_managed_threat_list_ids]
}

run "managed_threat_list_wrong_id_refused" {
  command = plan

  override_data {
    target = data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsMalwareDomainList"]
    values = {
      name = "AWSManagedDomainsAggregateThreatList"
    }
  }

  expect_failures = [data.aws_route53_resolver_firewall_domain_list.managed]
}
