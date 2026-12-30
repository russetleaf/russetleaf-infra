# The GitHub OIDC provider and the CI roles in one account (Phase 1 step 2.1 spec,
# "The roles"): plan, apply and audit, or the audit role alone. Every trust policy
# checks the audience, the GitHub organization's and repository's IDs (which do
# not change with a rename) and a literal sub in GitHub's immutable subject format.
# Conditions on different keys are combined with AND, so each case is its own
# statement. The roles' access to state and the passphrase is in the root module
# (state-access.tf), next to the bucket, key and secret it names. An account holding
# more than one root module (russetleaf-aws, Phase 3 step 1.1 spec) gets an apply role
# per environment instead, each trusting only its own workflows.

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
  sub_plan  = "${var.sub_prefix}:environment:plan"
  sub_main  = "${var.sub_prefix}:ref:refs/heads/main"
  sub_apply = "${var.sub_prefix}:environment:apply"

  # Each environment apply role's subject: the module's repository's apply environment,
  # or the subject input's repository (step 1.1 spec, decision 3, pending)
  env_subjects = { for k, env in var.environments : k => (env.subject == null ?
    { sub = local.sub_apply, repository_id = var.github_repo_id } :
    { sub = "${env.subject.sub_prefix}:environment:${env.subject.environment}", repository_id = env.subject.repository_id }
  ) }
}

data "aws_caller_identity" "this" {}

locals {
  # Built from the account, so every trust policy is known at plan time and can be
  # checked with Access Analyzer before the apply; depends_on keeps the order
  provider_arn = "arn:aws:iam::${data.aws_caller_identity.this.account_id}:oidc-provider/${local.token}"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.token}"
  client_id_list = ["sts.amazonaws.com"]
  # No thumbprint: AWS trusts GitHub's certificate through its own library of root CAs
}

# --- Trust policies ---

data "aws_iam_policy_document" "trust_plan" {
  # checkov:skip=CKV_AWS_358:Checkov's repo pattern does not know GitHub's immutable subject format (repo:owner@ID/repo@ID:...); the sub is literal, and the organization and repository IDs are checked too
  count = var.plan_and_apply ? 1 : 0

  # Only jobs in the plan environment, which the operator approves for each run (the
  # pull requests' plan job; envs/github/environments.tf). Not every pull request: any
  # party able to open one in the repository (the Renovate app included) could
  # otherwise run code with this role and read the state passphrase (project review
  # 2026-12-27, finding 2a). The environment has no branch rule, since pull requests'
  # branches must deploy to it; GitHub puts the environment in the sub instead of
  # pull_request when the job references one.
  statement {
    sid     = "PlanEnvironment"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    dynamic "condition" {
      for_each = merge(local.common, { "${local.token}:sub" = local.sub_plan })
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
      identifiers = [local.provider_arn]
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
  # checkov:skip=CKV_AWS_358:Checkov's repo pattern does not know GitHub's immutable subject format (repo:owner@ID/repo@ID:...); the sub is literal, and the organization and repository IDs are checked too
  count = var.plan_and_apply ? 1 : 0

  # Only jobs in the protected apply environment (a required reviewer, main only)
  statement {
    sid     = "ApplyEnvironment"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    dynamic "condition" {
      # The environment's own rule allows only main; ref checks it here too, as Access
      # Analyzer recommends when the sub names no branch
      for_each = merge(local.common, {
        "${local.token}:sub" = local.sub_apply
        "${local.token}:ref" = "refs/heads/main"
      })
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

data "aws_iam_policy_document" "trust_env_apply" {
  # checkov:skip=CKV_AWS_358:Checkov's repo pattern does not know GitHub's immutable subject format (repo:owner@ID/repo@ID:...); requirement: each environment's apply role must trust that environment's apply jobs by GitHub's immutable sub, which the pattern cannot match; used only for these roles' trust; controls: the literal sub (environment apply, which has a required reviewer and allows main only), repository_owner_id, repository_id, ref refs/heads/main and the environment's named workflows; which repository the sub and repository ID name is PENDING step 1.1 decision 3 (the subject input)
  for_each = var.environments

  # One environment's apply role (Phase 3 step 1.1 spec): only jobs in the protected
  # apply environment (a required reviewer, main only), on main, in one of the
  # environment's named workflows (for the demo stack, demo-up and demo-down), so no
  # other workflow, a merge's apply included, can apply that root module. The
  # workflow claim is the workflow's name, as in the drift and Prowler statements.
  # The sub and the repository ID are the environment's subject (env_subjects above),
  # an input while the step 1.1 spec's decision 3 is pending.
  statement {
    sid     = "ApplyEnvironmentWorkflows"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    dynamic "condition" {
      for_each = merge(
        { for k, v in local.common : k => [v] },
        {
          "${local.token}:repository_id" = [local.env_subjects[each.key].repository_id]
          "${local.token}:sub"           = [local.env_subjects[each.key].sub]
          "${local.token}:ref"           = ["refs/heads/main"]
          "${local.token}:workflow"      = each.value.apply_workflows
        },
      )
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = condition.value
      }
    }
  }
}

data "aws_iam_policy_document" "trust_audit" {
  # checkov:skip=CKV_AWS_358:Checkov's repo pattern does not know GitHub's immutable subject format (repo:owner@ID/repo@ID:...); the sub is literal, and the organization and repository IDs are checked too
  # Prowler on main (step 7.5), by its workflow name only
  statement {
    sid     = "ProwlerOnMain"
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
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
  description          = "OpenTofu plans from GitHub Actions: the plan environment (pull requests, approved by the operator), and the opentofu-drift workflow on main (read-only)"
  assume_role_policy   = data.aws_iam_policy_document.trust_plan[0].json
  max_session_duration = 3600

  depends_on = [aws_iam_openid_connect_provider.github]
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

  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role" "env_apply" {
  for_each = var.environments

  name                 = "rl-${var.account_code}-github-${each.key}-apply"
  description          = "OpenTofu applies of the ${each.key} environment from GitHub Actions: the ${join(" and ", each.value.apply_workflows)} workflows in the apply environment on main; the steps that add its resources add its permissions"
  assume_role_policy   = data.aws_iam_policy_document.trust_env_apply[each.key].json
  max_session_duration = 3600

  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role" "audit" {
  name                 = "rl-${var.account_code}-github-audit"
  description          = "Prowler from GitHub Actions: the prowler workflow on main (read-only)"
  assume_role_policy   = data.aws_iam_policy_document.trust_audit.json
  max_session_duration = 3600

  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy_attachment" "audit" {
  # Fixed keys: the Prowler policy's ARN is only known after it is created
  for_each = {
    security_audit    = "arn:aws:iam::aws:policy/SecurityAudit"
    view_only         = "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"
    prowler_additions = aws_iam_policy.prowler_additions.arn
  }

  role       = aws_iam_role.audit.name
  policy_arn = each.value
}

resource "aws_iam_policy" "prowler_additions" {
  name        = "rl-${var.account_code}-prowler-additions"
  description = "The read-only permissions some Prowler checks need beyond SecurityAudit and ViewOnlyAccess"
  policy      = var.prowler_additions_json
}
