# The consolidated budget and the cost allocation tags (Phase 1 step 2.0 spec).
#
# The budget was created by hand in step 0.1 (AWS management account setup guide,
# Part 1, step 13) as a bridge: a cost guardrail from the account's first day, before
# OpenTofu could sign in. It was imported once, in step 2.0 (Part 2, step 11; the
# import block is in russetleaf-infra #17, `git show 7683706:envs/org/budgets.tf`),
# and is managed only here since. If it is deleted, an apply creates it again. It
# covers every account in the Organization (consolidated billing); the per-account
# budgets are below. Names follow ADR 1065 (the AWS naming convention).

resource "aws_budgets_budget" "monthly" {
  name         = "rl-org-budget"
  budget_type  = "COST"
  limit_amount = "50.0"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # 85% of the actual cost and 100% of the forecast, to the management account's
  # group address (in org.tfvars)
  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 85
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.budget_alert_email]
  }

  lifecycle {
    # The provider replaces a budget whose name changes: the new one is created
    # before the old one is deleted, so spending is never unwatched.
    create_before_destroy = true

    # The console set metrics = ["UnblendedCost"] when it created the budget in step
    # 0.1. The provider accepts metrics only with a filter_expression, which would
    # change the budget, and without it would remove the metric; so OpenTofu leaves
    # the console's setting as it is.
    ignore_changes = [metrics]
  }
}

# The project's tag keys as cost allocation tags, in the management account, where
# they apply to the whole Organization. A tag key can be activated only once it is
# on a resource; the first four are on the OUs, policies and permission sets. Stack
# (edge or demo, Phase 3 step 1.2) is first carried by envs/aws-edge's resources, so
# this is applied only after envs/aws-edge's first apply, and before the first demo,
# since step 4.2's cost report groups by it. Costs are tagged only from activation
# onward.
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = toset(["Env", "ManagedBy", "Project", "Site", "Stack"])

  tag_key = each.key
  status  = "Active"
}

# Cost Anomaly Detection: the monitor of AWS services and its daily alert
# subscription, which AWS set up when Cost Explorer was first opened in step 0.1
# (Part 1, step 14), with the thresholds set by hand there ($10 and 20% above
# expected spend; an alert needs both). Like the budget, they were a bridge until
# OpenTofu could sign in, and were imported once in step 2.0 (the import blocks are in
# russetleaf-infra #18's description, as the ARNs are looked up, not written here).
# The import keeps AWS's default names until the code's names (ADR 1065) are applied:
# the monitor is renamed in place, and the subscription replaced.
resource "aws_ce_anomaly_monitor" "services" {
  name              = "rl-org-anomaly-services"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "daily" {
  name             = "rl-org-anomaly-daily"
  frequency        = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.services.arn]

  # The provider replaces a subscription whose name changes, so the new one is
  # created first.
  lifecycle {
    create_before_destroy = true
  }

  subscriber {
    type    = "EMAIL"
    address = var.budget_alert_email
  }

  threshold_expression {
    and {
      dimension {
        key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
        match_options = ["GREATER_THAN_OR_EQUAL"]
        values        = ["10"]
      }
    }
    and {
      dimension {
        key           = "ANOMALY_TOTAL_IMPACT_PERCENTAGE"
        match_options = ["GREATER_THAN_OR_EQUAL"]
        values        = ["20"]
      }
    }
  }
}

# One budget per member account, within the consolidated one (step 2.0 spec,
# decisions): $15 for russetleaf-onprem and russetleaf-security-tooling, $5 for each
# of the others, with the same two alerts to the account's group address. A budget
# in the management account filtered to a member account tracks that account's
# costs: "a management account can create a budget that tracks a specific member
# account's cost"
# (https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html).
# The filter is a filter_expression, which needs metrics, rather than cost_filter,
# whose API field (CostFilters) AWS marks deprecated: "This member has been
# deprecated."
# (https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_budgets_Budget.html).
# Forecast alerts stay silent until AWS has about five weeks of an account's usage:
# "AWS requires approximately 5 weeks of usage data to generate budget forecasts."
# (https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-best-practices.html).
# These budgets have no actions, and "You can monitor and receive notifications on
# your budgets free of charge."
# (https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/).
locals {
  account_budgets = {
    "russetleaf-backup"           = { code = "backup", limit = "5.0" }
    "russetleaf-shared-services"  = { code = "shared", limit = "5.0" }
    "russetleaf-log-archive"      = { code = "logs", limit = "5.0" }
    "russetleaf-security-tooling" = { code = "security", limit = "15.0" }
    "russetleaf-policy-test"      = { code = "policytest", limit = "5.0" }
    "russetleaf-onprem"           = { code = "onprem", limit = "15.0" }
  }
}

resource "aws_budgets_budget" "account" {
  for_each = local.account_budgets

  name         = "rl-${each.value.code}-budget"
  budget_type  = "COST"
  limit_amount = each.value.limit
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  metrics      = ["UnblendedCost"]

  filter_expression {
    dimensions {
      key    = "LINKED_ACCOUNT"
      values = [aws_organizations_account.this[each.key].id]
    }
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 85
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.account_emails[each.key]]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.account_emails[each.key]]
  }
}
