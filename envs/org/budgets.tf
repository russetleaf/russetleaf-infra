# The consolidated budget and the cost allocation tags (Phase 1 step 2.0 spec).
#
# The budget was created by hand in step 0.1 (AWS management account setup guide,
# Part 1), before OpenTofu could sign in, so a build from scratch imports it here; the
# import block looks up nothing but the management account's ID, and does nothing
# once the budget is in the state. It covers every account in the Organization
# (consolidated billing). The per-account budgets follow with the accounts.

import {
  to = aws_budgets_budget.monthly
  id = "${var.management_account_id}:RussetLeaf Monthly Cost Budget"
}

resource "aws_budgets_budget" "monthly" {
  name         = "RussetLeaf Monthly Cost Budget"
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
