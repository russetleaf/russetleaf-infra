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
#
# Above the allow-list, two rules block AWS's managed malware and botnet domain lists
# (step 1.3 decision 5, answered C), so a known-malicious name is blocked even under
# the allow-list's wildcards (*.us-east-1.amazonaws.com, *.s3.amazonaws.com). AWS
# Security Reference Architecture: "DNS Firewall SHOULD block known-malicious domains
# (for example, AWS managed domain lists)"; CIS Controls v8 safeguard 9.2. Whether
# they block from the first demo or alert in it first is pending the operator (the
# step 1.3 spec's pending decision 1 of 10 of 2026-12-29, recommended B): until it is
# answered they take the catch-all rule's mode (option B), since AWS advises testing
# a managed list "with the rule action set to Alert" first (Route 53 Developer Guide,
# "Managed domain lists"); option A would set their action to BLOCK always.
#
# The AWS provider reads a domain list only by its ID, so the root module passes the
# managed lists' IDs in the Region (aws route53resolver list-firewall-domain-lists),
# and the plan stops if an ID is not the list of that exact name.

locals {
  # The managed lists blocked, each with its rule's name and priority (lower runs
  # first; the allow rule is 100)
  managed_threat_lists = {
    AWSManagedDomainsMalwareDomainList       = { name = "malware", priority = 10 }
    AWSManagedDomainsBotnetCommandandControl = { name = "botnet", priority = 20 }
  }
}

data "aws_route53_resolver_firewall_domain_list" "managed" {
  for_each = var.dns_firewall_block_managed_threat_lists ? local.managed_threat_lists : {}

  firewall_domain_list_id = var.dns_firewall_managed_threat_list_ids[each.key]

  lifecycle {
    postcondition {
      condition     = self.name == each.key
      error_message = "The domain list ID given for ${each.key} is not that AWS managed list."
    }
  }
}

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
resource "aws_route53_resolver_firewall_rule" "managed" {
  for_each = data.aws_route53_resolver_firewall_domain_list.managed

  # The action is pending the operator: the catch-all rule's mode (option B) until
  # the step 1.3 spec's pending decision 1 of 10 of 2026-12-29 is answered
  name                    = "${local.site_prefix}-dns-block-${local.managed_threat_lists[each.key].name}"
  action                  = var.dns_firewall_mode
  block_response          = var.dns_firewall_mode == "BLOCK" ? var.dns_firewall_block_response : null
  firewall_domain_list_id = each.value.firewall_domain_list_id
  firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.this.id
  priority                = local.managed_threat_lists[each.key].priority
}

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
