# The demo cost report's role in russetleaf-aws (Phase 3 step 4.2 spec, decision 2
# pending at option A), checked on a plan with mocked providers, so the test needs no
# credentials: its name, its trust (the cost-report environment, main, the
# demo-cost-report workflow) and its one permission, ce:GetCostAndUsage. The mocked
# providers are the same as demo_apply_role.tftest.hcl's.

mock_provider "aws" {
  alias = "shared"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "onprem"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "security"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "logs"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "backup"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "policytest"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "aws" {
  alias = "aws"

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::111111111111:policy/rl-test-policy"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
      key_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rl/test-abcdef"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:rl-test"
    }
  }
}

mock_provider "random" {
  mock_resource "random_string" {
    defaults = {
      result = "test1234"
    }
  }
}

variables {
  state_passphrase = "0123456789012345678901234567890123456789012345678901234567890123"
  account_ids = {
    shared     = "111111111111"
    onprem     = "222222222222"
    security   = "333333333333"
    logs       = "444444444444"
    backup     = "555555555555"
    policytest = "666666666666"
    aws        = "777777777777"
  }
}

run "cost_report_role" {
  command = plan

  assert {
    condition     = aws_iam_role.cost_report.name == "rl-aws-github-cost-report"
    error_message = "The role is rl-aws-github-cost-report (step 1.1 spec's pattern, rl-<account code>-github-<purpose>)."
  }

  assert {
    condition     = aws_iam_role.cost_report.max_session_duration == 3600
    error_message = "The role's sessions last at most an hour, as every CI role's."
  }
}

run "cost_report_trust" {
  command = plan

  assert {
    condition     = length(data.aws_iam_policy_document.cost_report_trust.statement) == 1
    error_message = "The trust policy has one statement."
  }

  assert {
    condition = { for c in one(data.aws_iam_policy_document.cost_report_trust.statement).condition : c.variable => one(c.values) } == {
      "token.actions.githubusercontent.com:aud"                 = "sts.amazonaws.com"
      "token.actions.githubusercontent.com:repository_owner_id" = "356014208"
      "token.actions.githubusercontent.com:repository_id"       = "1477102231"
      "token.actions.githubusercontent.com:sub"                 = "repo:russetleaf@356014208/russetleaf-infra@1477102231:environment:cost-report"
      "token.actions.githubusercontent.com:ref"                 = "refs/heads/main"
      "token.actions.githubusercontent.com:workflow"            = "demo-cost-report"
    }
    error_message = "Only russetleaf-infra's demo-cost-report workflow, in the cost-report environment on main, may assume the role."
  }

  assert {
    condition     = alltrue([for c in one(data.aws_iam_policy_document.cost_report_trust.statement).condition : c.test == "StringEquals"])
    error_message = "Every trust condition is an exact StringEquals, never a pattern."
  }

  assert {
    condition     = one(one(data.aws_iam_policy_document.cost_report_trust.statement).principals).identifiers == toset(["arn:aws:iam::777777777777:oidc-provider/token.actions.githubusercontent.com"])
    error_message = "The role trusts the GitHub OIDC provider in russetleaf-aws only."
  }
}

run "cost_report_permissions" {
  command = plan

  assert {
    condition     = length(data.aws_iam_policy_document.cost_report.statement) == 1
    error_message = "The role's policy has one statement."
  }

  assert {
    condition     = one(data.aws_iam_policy_document.cost_report.statement).actions == toset(["ce:GetCostAndUsage"])
    error_message = "The role may call ce:GetCostAndUsage and nothing else."
  }

  assert {
    condition     = one(data.aws_iam_policy_document.cost_report.statement).effect == "Allow"
    error_message = "The one statement allows."
  }
}
