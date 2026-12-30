# The daily demo cost report's role (Phase 3 step 4.2 spec, "The role"): the
# demo-cost-report workflow signs in with it and calls Cost Explorer's
# GetCostAndUsage, nothing else (tools/demo_cost_report.py).
#
# PENDING the operator: decision 2 of the step 4.2 spec (which account the report reads
# Cost Explorer from) is drafted here at its recommendation, option A, a role in
# russetleaf-aws that sees only that account's costs, which hold every demo charge.
# Option B would put rl-mgmt-github-cost-report in the management account instead.
# Nothing here is applied until the decision is answered.
#
# Trust: only russetleaf-infra's jobs in the cost-report environment (envs/github),
# on main, in the workflow named demo-cost-report: the same audience, organization
# and repository ID checks as every CI role (modules/github-roles), each condition
# key its own StringEquals, combined with AND. The OIDC provider is the one
# modules/github-roles creates in russetleaf-aws; its ARN is built from the account
# ID, so the trust policy is known at plan time for tools/check_plan.py.

locals {
  cost_report_role_name = "rl-aws-github-cost-report"
  cost_report_token     = "token.actions.githubusercontent.com"
  cost_report_provider  = "arn:aws:iam::${var.account_ids["aws"]}:oidc-provider/${local.cost_report_token}"
  cost_report_conditions = {
    "${local.cost_report_token}:aud"                 = "sts.amazonaws.com"
    "${local.cost_report_token}:repository_owner_id" = local.github_org_id
    "${local.cost_report_token}:repository_id"       = local.github_repo_id
    "${local.cost_report_token}:sub"                 = "${local.sub_prefix}:environment:cost-report"
    "${local.cost_report_token}:ref"                 = "refs/heads/main"
    "${local.cost_report_token}:workflow"            = "demo-cost-report"
  }
}

data "aws_iam_policy_document" "cost_report_trust" {
  # checkov:skip=CKV_AWS_358:Checkov's repo pattern does not know GitHub's immutable subject format (repo:owner@ID/repo@ID:...); the sub is literal, and the organization and repository IDs are checked too. Used only for the trust of rl-aws-github-cost-report, assumed by the demo-cost-report workflow on main in the cost-report environment, whose policy allows ce:GetCostAndUsage and nothing else
  provider = aws.aws

  statement {
    sid     = "CostReportOnMain"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.cost_report_provider]
    }
    dynamic "condition" {
      for_each = local.cost_report_conditions
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

# GetCostAndUsage supports no resource-level permissions, so it is on "*"; it reads
# cost and usage figures only, of this account alone (a member account sees only its
# own costs in Cost Explorer).
data "aws_iam_policy_document" "cost_report" {
  provider = aws.aws

  statement {
    sid       = "ReadCostAndUsage"
    effect    = "Allow"
    actions   = ["ce:GetCostAndUsage"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "cost_report" {
  provider = aws.aws

  name                 = local.cost_report_role_name
  description          = "The daily demo cost report from GitHub Actions: the demo-cost-report workflow in the cost-report environment on main; Cost Explorer GetCostAndUsage only (Phase 3 step 4.2)"
  assume_role_policy   = data.aws_iam_policy_document.cost_report_trust.json
  max_session_duration = 3600

  # IAM refuses a trust policy naming a provider that does not exist yet
  depends_on = [module.roles_aws]
}

resource "aws_iam_role_policy" "cost_report" {
  provider = aws.aws

  name   = "cost-and-usage-read"
  role   = aws_iam_role.cost_report.name
  policy = data.aws_iam_policy_document.cost_report.json
}
