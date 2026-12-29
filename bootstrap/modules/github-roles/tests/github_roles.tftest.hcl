# The CI roles module, checked on a plan with a mocked AWS provider, so the test needs
# no credentials (Phase 1 step 2.1; Phase 3 step 1.1, the per-environment apply roles)

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  # A mocked policy document's JSON would be a random string; any valid document serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  # A mocked ARN would be a random string, which the policy attachment refuses
  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-prowler-additions"
    }
  }
}

variables {
  account_code           = "test"
  plan_and_apply         = false
  sub_prefix             = "repo:russetleaf@1/russetleaf-infra@2"
  github_org_id          = "1"
  github_repo_id         = "2"
  prowler_additions_json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
}

run "audit_only_by_default" {
  command = plan

  assert {
    condition     = length(aws_iam_role.plan) == 0 && length(aws_iam_role.apply) == 0 && length(aws_iam_role.env_apply) == 0
    error_message = "Without plan_and_apply or environments, the account gets the audit role alone."
  }

  assert {
    condition     = aws_iam_role.audit.name == "rl-test-github-audit"
    error_message = "The audit role is rl-<account code>-github-audit."
  }
}

run "environment_apply_role" {
  command = plan

  variables {
    environments = {
      demo = { apply_workflows = ["demo-up", "demo-down"] }
    }
  }

  assert {
    condition     = keys(aws_iam_role.env_apply) == ["demo"] && aws_iam_role.env_apply["demo"].name == "rl-test-github-demo-apply"
    error_message = "Each environment's apply role is rl-<account code>-github-<environment>-apply (naming standard; step 1.1 spec)."
  }

  assert {
    condition     = aws_iam_role.env_apply["demo"].max_session_duration == 3600
    error_message = "The apply role's sessions last one hour at most, as the other CI roles'."
  }

  assert {
    condition     = length(aws_iam_role.plan) == 0 && length(aws_iam_role.apply) == 0
    error_message = "An environment's apply role adds no account-wide plan or apply role."
  }

  # One statement, so every condition below applies together (AND)
  assert {
    condition     = length(data.aws_iam_policy_document.trust_env_apply["demo"].statement) == 1
    error_message = "The environment apply role's trust has a single statement."
  }

  assert {
    condition = alltrue([for c in data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].condition :
    c.test == "StringEquals"])
    error_message = "Every trust condition is an exact match (StringEquals), never a pattern."
  }

  assert {
    condition = anytrue([for c in data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].condition :
    c.variable == "token.actions.githubusercontent.com:sub" && toset(c.values) == toset(["repo:russetleaf@1/russetleaf-infra@2:environment:apply"])])
    error_message = "Only jobs in the apply environment may assume the role."
  }

  assert {
    condition = anytrue([for c in data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].condition :
    c.variable == "token.actions.githubusercontent.com:ref" && toset(c.values) == toset(["refs/heads/main"])])
    error_message = "Only jobs on main may assume the role."
  }

  assert {
    condition = anytrue([for c in data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].condition :
    c.variable == "token.actions.githubusercontent.com:workflow" && toset(c.values) == toset(["demo-up", "demo-down"])])
    error_message = "Only the environment's named workflows may assume the role."
  }

  assert {
    condition = alltrue([for k in ["aud", "repository_owner_id", "repository_id"] :
      anytrue([for c in data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].condition :
    c.variable == "token.actions.githubusercontent.com:${k}"])])
    error_message = "The audience, the organization's ID and the repository's ID are checked, as in every trust policy."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.trust_env_apply["demo"].statement[0].actions) == toset(["sts:AssumeRoleWithWebIdentity"])
    error_message = "The trust allows sts:AssumeRoleWithWebIdentity only."
  }
}

run "environment_needs_workflows" {
  command = plan

  variables {
    environments = {
      demo = { apply_workflows = [] }
    }
  }

  expect_failures = [var.environments]
}

run "environment_name_is_short" {
  command = plan

  variables {
    environments = {
      "Demo-Stack" = { apply_workflows = ["demo-up"] }
    }
  }

  expect_failures = [var.environments]
}
