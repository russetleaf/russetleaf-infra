# The demo apply role's grant for the final-snapshot housekeeping (Phase 3 step 1.6
# spec, decision 4, answered A on 2026-12-29): scripts/aws/prune-final-snapshots.sh,
# run at the end of demo-down (step 5.1) with rl-aws-github-demo-apply, lists the
# manual snapshots and deletes all but the newest 3 named rl-aws-wordpress-final-*
# (the name pattern of modules/rds-mariadb's restore logic, decision 1).
#
# DeleteDBSnapshot is scoped to that name pattern in russetleaf-aws, so the role can
# delete no other snapshot. DescribeDBSnapshots supports no resource-level scope for
# a listing of every snapshot, so it is on "*", held to us-east-1 by
# aws:RequestedRegion. The account comes from var.account_ids, never a literal.

data "aws_iam_policy_document" "snapshot_prune" {
  provider = aws.aws

  statement {
    sid     = "DeleteFinalSnapshots"
    effect  = "Allow"
    actions = ["rds:DeleteDBSnapshot"]
    resources = [
      "arn:aws:rds:us-east-1:${var.account_ids["aws"]}:snapshot:rl-aws-wordpress-final-*",
    ]
  }

  statement {
    sid       = "ListSnapshots"
    effect    = "Allow"
    actions   = ["rds:DescribeDBSnapshots"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = ["us-east-1"]
    }
  }
}

resource "aws_iam_role_policy" "snapshot_prune" {
  provider = aws.aws

  name   = "snapshot-prune"
  role   = module.roles_aws.env_apply_role_names["demo"]
  policy = data.aws_iam_policy_document.snapshot_prune.json
}
