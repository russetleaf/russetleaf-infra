# The consolidated budget and the cost allocation tags (Phase 1 step 2.0 spec).
#
# The budget was created by hand in step 0.1 (AWS management account setup guide,
# Part 1, step 13) as a bridge: a cost guardrail from the account's first day, before
# OpenTofu could sign in. It was imported once, in step 2.0 (Part 2, step 11; the
# import block is in russetleaf-infra #17, `git show 7683706:envs/org/budgets.tf`),
# and is managed only here since. If it is deleted, an apply creates it again. It
# covers every account in the Organization (consolidated billing). The per-account
# budgets follow with the accounts. Names follow ADR 1065 (the AWS naming convention).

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
# on a resource; these four are on the OUs, policies and permission sets. Costs are
# tagged only from activation onward.
resource "aws_ce_cost_allocation_tag" "this" {
  for_each = toset(["Env", "ManagedBy", "Project", "Site"])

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
