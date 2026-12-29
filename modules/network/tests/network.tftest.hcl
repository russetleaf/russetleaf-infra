# The network module's settings, checked on a plan with a mocked AWS provider, so the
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
}

run "defaults" {
  command = plan

  assert {
    condition     = length(aws_subnet.public) == 3 && length(aws_subnet.private) == 3 && length(distinct(aws_subnet.private[*].availability_zone)) == 3
    error_message = "The network has a public and a private subnet in each of three zones."
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 1 && length(aws_eip.nat) == 1
    error_message = "One NAT Gateway by default."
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
    condition     = toset(keys(aws_vpc_endpoint.interface)) == toset(["eks-auth", "secretsmanager", "sqs", "sts"]) && alltrue([for e in aws_vpc_endpoint.interface : e.vpc_endpoint_type == "Interface" && e.private_dns_enabled])
    error_message = "EKS Auth, STS, SQS and Secrets Manager are reached through interface endpoints with private DNS."
  }

  assert {
    condition     = aws_vpc_endpoint.interface["eks-auth"].service_name == "com.amazonaws.us-east-1.eks-auth" && aws_vpc_endpoint.interface["eks-auth"].tags["Name"] == "rl-use1-eks-auth"
    error_message = "The EKS Auth endpoint, for EKS Pod Identity from the private subnets, is named rl-use1-eks-auth."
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
}

run "pending_settings_switchable" {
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
    error_message = "Each pending setting follows its variable."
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

run "three_nat_gateways" {
  command = plan

  variables {
    nat_gateway_count = 3
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 3 && length(aws_eip.nat) == 3
    error_message = "One NAT Gateway per zone when three are asked for."
  }
}

run "nat_count_out_of_range" {
  command = plan

  variables {
    nat_gateway_count = 0
  }

  expect_failures = [var.nat_gateway_count]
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
