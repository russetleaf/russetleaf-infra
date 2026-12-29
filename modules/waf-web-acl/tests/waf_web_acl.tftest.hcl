# The web ACL module's rules, checked on a plan with a mocked AWS provider, so the test
# needs no credentials (Phase 3 step 1.2)

mock_provider "aws" {
  # A mocked ARN would be a random string, which the logging configuration refuses
  mock_resource "aws_wafv2_web_acl" {
    defaults = {
      arn = "arn:aws:wafv2:us-east-1:111111111111:regional/webacl/rl-aws-alb/00000000-0000-0000-0000-000000000000"
    }
  }
}

variables {
  name  = "rl-aws-edge"
  scope = "CLOUDFRONT"
}

run "edge_five_rules" {
  command = plan

  # As the edge's caller sets it (spec 1.2 decision 3, decided A, russetleaf-docs #558)
  variables {
    max_rules                    = 5
    managed_rule_count_overrides = { core_rule_set = ["SizeRestrictions_BODY"] }
  }

  assert {
    condition     = length(aws_wafv2_web_acl.this.rule) == 5 && output.rule_count == 5
    error_message = "The edge web ACL must hold ADR 3009's five rules by default."
  }

  assert {
    condition = toset([for r in aws_wafv2_web_acl.this.rule : r.name]) == toset([
      "rl-aws-xmlrpc-block", "rl-aws-wp-login-rate", "AWSManagedRulesAmazonIpReputationList",
      "AWSManagedRulesKnownBadInputsRuleSet", "AWSManagedRulesCommonRuleSet",
    ])
    error_message = "The edge rules must be the core rule set, known bad inputs, IP reputation, the login rate limit and the xmlrpc block."
  }

  assert {
    condition     = aws_wafv2_web_acl.this.region == "us-east-1"
    error_message = "A CLOUDFRONT web ACL must be created in us-east-1."
  }

  assert {
    condition     = length(aws_wafv2_web_acl.this.default_action[0].allow) == 1
    error_message = "The default action must allow."
  }

  assert {
    condition     = alltrue([for r in aws_wafv2_web_acl.this.rule : length(r.action) == 0 || length(r.action[0].block) == 1])
    error_message = "The custom rules must block unless put in count mode."
  }

  assert {
    condition     = length(aws_wafv2_web_acl_logging_configuration.this) == 0
    error_message = "Logging is off unless asked for (the Free plan has no WAF logs)."
  }

  assert {
    condition     = one([for r in aws_wafv2_web_acl.this.rule : [for o in r.statement[0].managed_rule_group_statement[0].rule_action_override : o.name if length(o.action_to_use[0].count) == 1] if r.name == "AWSManagedRulesCommonRuleSet"]) == ["SizeRestrictions_BODY"]
    error_message = "The edge's caller counts the core rule set's SizeRestrictions_BODY (spec 1.2 decision 3, decided A)."
  }

  assert {
    condition = toset([for r in aws_wafv2_web_acl.this.rule : r.visibility_config[0].metric_name]) == toset([
      "rl-aws-xmlrpc-block", "rl-aws-wp-login-rate", "rl-aws-edge-ip-reputation",
      "rl-aws-edge-known-bad-inputs", "rl-aws-edge-core-rule-set",
    ])
    error_message = "Metric names must be lower case, rl-<scope>-<purpose>-<rule key> (a naming-standard rule pending the operator: Phase 1 step 5.2 spec, decision 5, russetleaf-docs #527)."
  }
}

run "no_rule_overrides_by_default" {
  command = plan

  assert {
    condition     = alltrue([for r in aws_wafv2_web_acl.this.rule : length(try(r.statement[0].managed_rule_group_statement[0].rule_action_override, [])) == 0])
    error_message = "No rule inside a managed group counts unless the caller names it."
  }
}

run "login_rate_rule" {
  command = plan

  assert {
    condition = one([
      for r in aws_wafv2_web_acl.this.rule : r.statement[0].rate_based_statement[0].scope_down_statement[0].byte_match_statement[0].search_string
      if r.name == "rl-aws-wp-login-rate"
    ]) == "/wp-login.php"
    error_message = "The rate-based rule must be scoped down to /wp-login.php."
  }

  assert {
    condition = one([
      for r in aws_wafv2_web_acl.this.rule : r.statement[0].rate_based_statement[0].limit
      if r.name == "rl-aws-wp-login-rate"
    ]) == 100
    error_message = "The login rate limit must default to 100 requests per window."
  }
}

run "six_rules_refused_on_free_plan" {
  command = plan

  variables {
    max_rules = 5
    rules = {
      anonymous_ip = true
    }
  }

  expect_failures = [aws_wafv2_web_acl.this]
}

run "load_test_count_mode" {
  command = plan

  variables {
    max_rules   = 5
    count_rules = ["login_rate_limit", "core_rule_set"]
  }

  assert {
    condition     = one([for r in aws_wafv2_web_acl.this.rule : length(r.action[0].count) if r.name == "rl-aws-wp-login-rate"]) == 1
    error_message = "A custom rule in count_rules must count instead of blocking."
  }

  assert {
    condition     = one([for r in aws_wafv2_web_acl.this.rule : length(r.override_action[0].count) if r.name == "AWSManagedRulesCommonRuleSet"]) == 1
    error_message = "A managed rule group in count_rules must have the count override."
  }
}

run "alb_full_rule_set" {
  command = plan

  variables {
    name  = "rl-aws-alb"
    scope = "REGIONAL"
    rules = {
      anonymous_ip = true
      sql_database = true
      php          = true
      wordpress    = true
    }
    count_rules = ["anonymous_ip"]
    # Checks the override mechanism only; the ALB's own value is pending (step 1.7 spec)
    managed_rule_count_overrides = { core_rule_set = ["SizeRestrictions_BODY"] }
    logging                      = true
    log_destination_arn          = "arn:aws:logs:us-east-1:111111111111:log-group:aws-waf-logs-rl-aws-alb"
  }

  assert {
    condition     = length(aws_wafv2_web_acl.this.rule) == 9
    error_message = "The ALB web ACL must hold all nine rules."
  }

  assert {
    condition     = one([for r in aws_wafv2_web_acl.this.rule : length(r.override_action[0].count) if r.name == "AWSManagedRulesAnonymousIpList"]) == 1
    error_message = "The anonymous IP list must be in count mode on the ALB (ADR 3009)."
  }

  assert {
    condition     = one([for r in aws_wafv2_web_acl.this.rule : r.statement[0].managed_rule_group_statement[0].rule_action_override[0].name if r.name == "AWSManagedRulesCommonRuleSet"]) == "SizeRestrictions_BODY"
    error_message = "A rule named in managed_rule_count_overrides must be overridden to count."
  }

  assert {
    condition     = length(aws_wafv2_web_acl_logging_configuration.this) == 1
    error_message = "Logging must be on when asked for."
  }
}
