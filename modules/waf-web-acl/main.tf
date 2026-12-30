# An AWS WAF web ACL for aws.russetleaf.dev (ADR 3009): for CloudFront (scope
# CLOUDFRONT, created in us-east-1) or for the ALB (REGIONAL). Each rule is turned on
# or off in var.rules, and any rule can be put in count mode, as the edge load test
# needs. The edge's defaults are its five rules: the core rule set, known bad inputs,
# the Amazon IP reputation list, a rate-based rule on /wp-login.php and a block of
# /xmlrpc.php. The default action allows; the rules block.

locals {
  # The AWS managed rule groups the module knows, in evaluation order, with each one's
  # priority; the cheapest and broadest (IP lists) are evaluated first
  managed_groups = {
    ip_reputation    = { priority = 20, group = "AWSManagedRulesAmazonIpReputationList" }
    anonymous_ip     = { priority = 30, group = "AWSManagedRulesAnonymousIpList" }
    known_bad_inputs = { priority = 40, group = "AWSManagedRulesKnownBadInputsRuleSet" }
    core_rule_set    = { priority = 50, group = "AWSManagedRulesCommonRuleSet" }
    sql_database     = { priority = 60, group = "AWSManagedRulesSQLiRuleSet" }
    php              = { priority = 70, group = "AWSManagedRulesPHPRuleSet" }
    wordpress        = { priority = 80, group = "AWSManagedRulesWordPressRuleSet" }
  }

  enabled_managed = { for k, v in local.managed_groups : k => v if var.rules[k] }

  rule_count = length([for k, v in var.rules : k if v])

  # The custom rules' names, rl-<scope>-<purpose> with the web ACL's own scope (spec
  # 1.2's Approach): rl-aws-xmlrpc-block and rl-aws-wp-login-rate
  name_prefix        = regex("^rl-[a-z0-9]+", var.name)
  xmlrpc_rule_name   = "${local.name_prefix}-xmlrpc-block"
  wp_login_rule_name = "${local.name_prefix}-wp-login-rate"

  # CloudFront web ACLs must be created in us-east-1; a REGIONAL one uses the provider's Region
  region = var.scope == "CLOUDFRONT" ? "us-east-1" : null
}

resource "aws_wafv2_web_acl" "this" {
  # checkov:skip=CKV_AWS_192:Checkov cannot see into the dynamic rule blocks; the known bad inputs group, which blocks the Log4j lookups, is on by default (rules.known_bad_inputs) and tested
  # checkov:skip=CKV2_AWS_31:PENDING the operator (no brief yet): no decision accepts WAF logging off (step 5.2 decision 7A covers only CloudFront.4, .5 and .17, and ADR 3009 does not accept it). As built: optional (var.logging), off on the CloudFront web ACL, whose flat-rate Free plan has no WAF logs, and on for the ALB's web ACL from envs/aws
  region      = local.region
  name        = var.name
  description = var.description
  scope       = var.scope

  default_action {
    allow {}
  }

  # /xmlrpc.php is blocked outright: WordPress's XML-RPC endpoint is a common target of
  # password guessing and pingback abuse, and the site does not use it
  dynamic "rule" {
    for_each = var.rules.block_xmlrpc ? ["block_xmlrpc"] : []
    content {
      name     = local.xmlrpc_rule_name
      priority = 0

      action {
        dynamic "block" {
          for_each = contains(var.count_rules, rule.value) ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = contains(var.count_rules, rule.value) ? [1] : []
          content {}
        }
      }

      statement {
        byte_match_statement {
          search_string         = "/xmlrpc.php"
          positional_constraint = "ENDS_WITH"
          field_to_match {
            uri_path {}
          }
          text_transformation {
            priority = 0
            type     = "URL_DECODE"
          }
          text_transformation {
            priority = 1
            type     = "LOWERCASE"
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = local.xmlrpc_rule_name
        sampled_requests_enabled   = true
      }
    }
  }

  # Password guessing on the login page: each IP address may send var.login_rate_limit
  # requests to /wp-login.php per window
  dynamic "rule" {
    for_each = var.rules.login_rate_limit ? ["login_rate_limit"] : []
    content {
      name     = local.wp_login_rule_name
      priority = 10

      action {
        dynamic "block" {
          for_each = contains(var.count_rules, rule.value) ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = contains(var.count_rules, rule.value) ? [1] : []
          content {}
        }
      }

      statement {
        rate_based_statement {
          limit                 = var.login_rate_limit
          evaluation_window_sec = var.login_rate_window_seconds
          aggregate_key_type    = "IP"

          scope_down_statement {
            byte_match_statement {
              search_string         = "/wp-login.php"
              positional_constraint = "ENDS_WITH"
              field_to_match {
                uri_path {}
              }
              text_transformation {
                priority = 0
                type     = "URL_DECODE"
              }
              text_transformation {
                priority = 1
                type     = "LOWERCASE"
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = local.wp_login_rule_name
        sampled_requests_enabled   = true
      }
    }
  }

  dynamic "rule" {
    for_each = local.enabled_managed
    content {
      name     = rule.value.group
      priority = rule.value.priority

      override_action {
        dynamic "none" {
          for_each = contains(var.count_rules, rule.key) ? [] : [1]
          content {}
        }
        dynamic "count" {
          for_each = contains(var.count_rules, rule.key) ? [1] : []
          content {}
        }
      }

      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.value.group

          dynamic "rule_action_override" {
            for_each = toset(lookup(var.managed_rule_count_overrides, rule.key, []))
            content {
              name = rule_action_override.value
              action_to_use {
                count {}
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        # Lower case, rl-<scope>-<purpose>-<rule key> (rl-onprem-media-core-rule-set),
        # like every project name (step 5.2 spec, decision 18, proposed in
        # russetleaf-docs #527, pending)
        metric_name              = "${var.name}-${replace(rule.key, "_", "-")}"
        sampled_requests_enabled = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = var.name
    sampled_requests_enabled   = true
  }

  lifecycle {
    precondition {
      condition     = var.max_rules == null || local.rule_count <= coalesce(var.max_rules, 0)
      error_message = "The web ACL would hold more rules than max_rules allows (5 on CloudFront's flat-rate Free plan, ADR 3009); switch one off or put a test rule in its place."
    }

    precondition {
      condition     = alltrue([for k in keys(var.managed_rule_count_overrides) : contains(keys(local.managed_groups), k)])
      error_message = "managed_rule_count_overrides may name only managed rule groups' keys in var.rules."
    }

    precondition {
      condition     = !var.logging || var.log_destination_arn != null
      error_message = "logging needs log_destination_arn."
    }
  }
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  count = var.logging ? 1 : 0

  region                  = local.region
  resource_arn            = aws_wafv2_web_acl.this.arn
  log_destination_configs = [var.log_destination_arn]
}
