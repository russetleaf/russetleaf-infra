# Route 53 Resolver DNS Firewall on the VPC (Phase 3 plan step 1.3; ADR 1017): the
# domains the stack needs are allowed, and every other lookup is alerted on or
# blocked, by dns_firewall_mode, so that even a compromised node cannot look up a
# command-and-control or data-exfiltration domain. The first demo runs in ALERT mode
# to complete the list from the Resolver query logs, then the mode becomes BLOCK.
# DNS Firewall fails closed (step 1.3 decision 2, answered A; NIST SP 800-53 Rev. 5
# SC-7(18) Fail Secure): when Resolver gets no reply from DNS Firewall, it blocks the
# lookup with SERVFAIL rather than letting it through unfiltered. In BLOCK mode a
# lookup outside the allow-list gets NODATA (decision 3, answered A). The rule
# group's association has no mutation protection (decision 4, answered A): the demo
# apply role's IAM permissions and the SCPs limit who may change it.

resource "aws_route53_resolver_firewall_domain_list" "allowed" {
  name    = "${local.site_prefix}-dns-allow"
  domains = var.dns_firewall_allowed_domains

  tags = var.tags
}

resource "aws_route53_resolver_firewall_domain_list" "all" {
  name    = "${local.site_prefix}-dns-block-all"
  domains = ["*"]

  tags = var.tags
}

resource "aws_route53_resolver_firewall_rule_group" "this" {
  name = "${local.site_prefix}-dns-allow"

  tags = var.tags
}

# Rules run in priority order, lowest first, and the first match decides
resource "aws_route53_resolver_firewall_rule" "allow" {
  name                    = "${local.site_prefix}-dns-allow"
  action                  = "ALLOW"
  firewall_domain_list_id = aws_route53_resolver_firewall_domain_list.allowed.id
  firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.this.id
  priority                = 100
}

resource "aws_route53_resolver_firewall_rule" "others" {
  name                    = "${local.site_prefix}-dns-block-all"
  action                  = var.dns_firewall_mode
  block_response          = var.dns_firewall_mode == "BLOCK" ? var.dns_firewall_block_response : null
  firewall_domain_list_id = aws_route53_resolver_firewall_domain_list.all.id
  firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.this.id
  priority                = 200
}

resource "aws_route53_resolver_firewall_rule_group_association" "this" {
  name                   = "${local.site_prefix}-dns-allow"
  firewall_rule_group_id = aws_route53_resolver_firewall_rule_group.this.id
  vpc_id                 = aws_vpc.this.id
  priority               = 101
  mutation_protection    = var.dns_firewall_mutation_protection ? "ENABLED" : "DISABLED"

  tags = var.tags
}

resource "aws_route53_resolver_firewall_config" "this" {
  resource_id        = aws_vpc.this.id
  firewall_fail_open = var.dns_firewall_fail_open ? "ENABLED" : "DISABLED"
}
