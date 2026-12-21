# The GitHub OIDC provider and the CI roles in one account (Phase 1 step 2.1 spec,
# "The roles"): plan, apply and audit, or the audit role alone. Every trust policy
# checks the audience, the GitHub organization's and repository's IDs (which do
# not change with a rename) and a literal sub in GitHub's immutable subject format.
# Conditions on different keys are combined with AND, so each case is its own
# statement. The roles' access to state and the passphrase is in the root module
# (state-access.tf), next to the bucket, key and secret it names.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

locals {
  token = "token.actions.githubusercontent.com"

  # Checked in every statement
  common = {
    "${local.token}:aud"                 = "sts.amazonaws.com"
    "${local.token}:repository_owner_id" = var.github_org_id
    "${local.token}:repository_id"       = var.github_repo_id
  }

  # The sub claims, written out in full (GitHub's immutable format)
  sub_pull_request = "${var.sub_prefix}:pull_request"
  sub_main         = "${var.sub_prefix}:ref:refs/heads/main"
  sub_apply        = "${var.sub_prefix}:environment:apply"

}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.token}"
  client_id_list = ["sts.amazonaws.com"]
  # No thumbprint: AWS trusts GitHub's certificate through its own library of root CAs
}

# --- Trust policies ---

data "aws_iam_policy_document" "trust_plan" {
  count = var.plan_and_apply ? 1 : 0

  # Pull requests (a job that references no environment)
  statement {
    sid     = "PullRequests"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    dynamic "condition" {
      for_each = merge(local.common, { "${local.token}:sub" = local.sub_pull_request })
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }

  # The weekly drift check on main (step 2.4), by its workflow name only
  statement {
    sid     = "DriftCheckOnMain"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    dynamic "condition" {
      for_each = merge(local.common, {
        "${local.token}:sub"      = local.sub_main
        "${local.token}:workflow" = "opentofu-drift"
      })
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

data "aws_iam_policy_document" "trust_apply" {
  count = var.plan_and_apply ? 1 : 0

  # Only jobs in the protected apply environment (a required reviewer, main only)
  statement {
    sid     = "ApplyEnvironment"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    dynamic "condition" {
      for_each = merge(local.common, { "${local.token}:sub" = local.sub_apply })
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

data "aws_iam_policy_document" "trust_audit" {
  # Prowler on main (step 7.5), by its workflow name only
  statement {
    sid     = "ProwlerOnMain"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    dynamic "condition" {
      for_each = merge(local.common, {
        "${local.token}:sub"      = local.sub_main
        "${local.token}:workflow" = "prowler"
      })
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

# --- The roles ---

resource "aws_iam_role" "plan" {
  count = var.plan_and_apply ? 1 : 0

  name                 = "rl-${var.account_code}-github-plan"
  description          = "OpenTofu plans from GitHub Actions: pull requests, and the opentofu-drift workflow on main (read-only)"
  assume_role_policy   = data.aws_iam_policy_document.trust_plan[0].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "plan_read_only" {
  count = var.plan_and_apply ? 1 : 0

  role       = aws_iam_role.plan[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}


resource "aws_iam_role" "apply" {
  count = var.plan_and_apply ? 1 : 0

  name                 = "rl-${var.account_code}-github-apply"
  description          = "OpenTofu applies from GitHub Actions, only in the apply environment; each environment adds its own permissions (step 2.3 and later)"
  assume_role_policy   = data.aws_iam_policy_document.trust_apply[0].json
  max_session_duration = 3600
}


resource "aws_iam_role" "audit" {
  name                 = "rl-${var.account_code}-github-audit"
  description          = "Prowler from GitHub Actions: the prowler workflow on main (read-only)"
  assume_role_policy   = data.aws_iam_policy_document.trust_audit.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "audit" {
  for_each = toset([
    "arn:aws:iam::aws:policy/SecurityAudit",
    "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
    aws_iam_policy.prowler_additions.arn,
  ])

  role       = aws_iam_role.audit.name
  policy_arn = each.value
}

resource "aws_iam_policy" "prowler_additions" {
  name        = "rl-${var.account_code}-prowler-additions"
  description = "The read-only permissions some Prowler checks need beyond SecurityAudit and ViewOnlyAccess"
  policy      = var.prowler_additions_json
}
