# The demo VPC (Phase 3 plan step 1.3; step 1.3 spec): rl-use1-vpc on 10.30.0.0/16
# across us-east-1a, -b and -c, three zonal NAT gateways (decision 1, B), the S3
# gateway endpoint and the interface endpoints, the default security group with no
# rules, the subnet tags for the Load Balancer Controller and Karpenter, flow logs and
# Resolver query logs to Log Archive, and DNS Firewall (module vpc-network). The
# module's defaults are the operator's answers to decisions 2 to 6; this root sets only
# what comes from outside the module: the Log Archive bucket, the managed lists' IDs,
# the firewall's mode and the allow-list, which is kept in dns-allowed-domains.txt so
# that every addition is reviewed in a pull request.

locals {
  # One name per line, ending with a dot as DNS Firewall stores it; blank lines and
  # lines starting with # are skipped
  dns_allowed_domains = [
    for line in split("\n", file("${path.module}/dns-allowed-domains.txt")) :
    trimspace(line) if trimspace(line) != "" && !startswith(trimspace(line), "#")
  ]

  # The module's default, given here so that database.tf can check the zones' IDs
  # against RDS Proxy's limits
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

module "network" {
  source = "../../modules/vpc-network"

  availability_zones = local.availability_zones

  log_archive_bucket_arn               = var.log_archive_bucket_arn
  dns_firewall_managed_threat_list_ids = var.dns_firewall_managed_threat_list_ids
  dns_firewall_mode                    = var.dns_firewall_mode
  dns_firewall_allowed_domains         = local.dns_allowed_domains
}
