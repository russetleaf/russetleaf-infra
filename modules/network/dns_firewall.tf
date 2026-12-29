# Route 53 Resolver DNS Firewall on the VPC (Phase 3 plan step 1.3; ADR 1017): the
# domains the stack needs are allowed, and every other lookup is alerted on or
# blocked, by dns_firewall_mode, so that even a compromised node cannot look up a
# command-and-control or data-exfiltration domain. The first demo runs in ALERT mode
# to complete the list from the Resolver query logs, then the mode becomes BLOCK.

resource "aws_route53_resolver_firewall_domain_list" "allowed" {
  name    = "${local.prefix}-dns-allowed"
  domains = var.dns_firewall_allowed_domains

  tags = var.tags
}

resource "aws_route53_resolver_firewall_domain_list" "all" {
  name    = "${local.prefix}-dns-all"
  domains = ["*"]

  tags = var.tags
}

resource "aws_route53_resolver_firewall_rule_group" "this" {
  name = "${local.prefix}-dns-firewall"

  tags = var.tags
}

# Rules run in priority order, lowest first, and the first match decides
resource "aws_route53_resolver_firewall_rule" "allow" {
  name                    = "${local.prefix}-dns-allow"
  action                  = "ALLOW"
  firewall_domain_list_id = aws_route53_resolver_firewall_domain_list.allowed.id
  firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.this.id
  priority                = 100
}

resource "aws_route53_resolver_firewall_rule" "others" {
  name                    = "${local.prefix}-dns-others"
  action                  = var.dns_firewall_mode
  block_response          = var.dns_firewall_mode == "BLOCK" ? "NODATA" : null
  firewall_domain_list_id = aws_route53_resolver_firewall_domain_list.all.id
  firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.this.id
  priority                = 200
}

# Mutation protection stays off, so that the demo stack's destroy can remove the
# association; who may change it is limited by IAM instead
resource "aws_route53_resolver_firewall_rule_group_association" "this" {
  name                   = "${local.prefix}-dns-firewall"
  firewall_rule_group_id = aws_route53_resolver_firewall_rule_group.this.id
  vpc_id                 = aws_vpc.this.id
  priority               = 101
  mutation_protection    = "DISABLED"

  tags = var.tags
}

# Fail closed: when DNS Firewall cannot evaluate a lookup, Resolver refuses it rather
# than letting it through unfiltered
resource "aws_route53_resolver_firewall_config" "this" {
  resource_id        = aws_vpc.this.id
  firewall_fail_open = "DISABLED"
}
