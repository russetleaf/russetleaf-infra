# The secrets CI reads besides the state passphrase (Phase 1 step 2.4 spec, decisions 3
# and 6), in russetleaf-shared-services, under their own KMS key: the two GitHub Apps'
# keys for envs/github, and the #rl-security webhook for the drift check. Each is
# readable by exactly one role: the read app's key and the webhook by the plan role,
# the write app's key by the apply role only, so no pull-request job can obtain a token
# that changes the organization's settings. The values are put by the operator from
# Bitwarden (GitHub organization guide, Part 13), never through this module's state.

locals {
  shared_plan_role  = "arn:aws:iam::${var.account_ids["shared"]}:role/rl-shared-github-plan"
  shared_apply_role = "arn:aws:iam::${var.account_ids["shared"]}:role/rl-shared-github-apply"

  ci_secrets = {
    "rl/org/github/opentofu-read-app" = {
      description = "GitHub App russetleaf-opentofu-read: app ID, installation ID, private key (plans)"
      reader      = local.shared_plan_role
    }
    "rl/org/github/opentofu-app" = {
      description = "GitHub App russetleaf-opentofu: app ID, installation ID, private key (applies)"
      reader      = local.shared_apply_role
    }
    "rl/org/slack/security-webhook" = {
      description = "Slack #rl-security incoming webhook, for the opentofu-drift workflow"
      reader      = local.shared_plan_role
    }
  }
}

data "aws_iam_policy_document" "ci_secrets_key" {
  provider = aws.shared
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-ci-secrets, the key of the GitHub Apps' keys and the drift webhook (step 2.4 spec, decisions 3 and 6); limited by Decrypt for the plan and apply roles and the operator's admin sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), each secret's resource policy denying its value to all but its one reader, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-ci-secrets, the key of the GitHub Apps' keys and the drift webhook (step 2.4 spec, decisions 3 and 6); limited by Decrypt for the plan and apply roles and the operator's admin sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), each secret's resource policy denying its value to all but its one reader, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec); used only for alias/rl-org-ci-secrets, the key of the GitHub Apps' keys and the drift webhook (step 2.4 spec, decisions 3 and 6); limited by Decrypt for the plan and apply roles and the operator's admin sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), each secret's resource policy denying its value to all but its one reader, yearly rotation and a 30-day deletion window, and prevent_destroy
  statement {
    sid       = "AccountRoot"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.shared_root]
    }
  }

  statement {
    sid       = "CiRolesThroughSecretsManager"
    actions   = ["kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.shared_plan_role, local.shared_apply_role]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
  }

  # The operator's admin session puts the values (GenerateDataKey through Secrets Manager)
  statement {
    sid       = "OperatorPutsValues"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [local.shared_root]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["${local.sso_role_arn}_admin_*"]
    }
  }
}

resource "aws_kms_key" "ci_secrets" {
  provider = aws.shared

  description             = "CI secrets: the GitHub Apps' keys and the drift webhook"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.ci_secrets_key.json

  depends_on = [module.roles_shared]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "ci_secrets" {
  provider = aws.shared

  name          = "alias/rl-org-ci-secrets"
  target_key_id = aws_kms_key.ci_secrets.key_id
}

resource "aws_secretsmanager_secret" "ci" {
  # checkov:skip=CKV2_AWS_57:Requirement: the GitHub Apps' private keys and the Slack webhook are made new only by hand, on GitHub and in Slack, so no rotation function could replace them (ADR 1019 rejects custom rotation Lambdas for the Cloudflare, Slack and Google OAuth tokens, and does not cover these three); used only for the three CI secrets; limited by rotation by hand on ADR 1061's schedule (the Apps' keys yearly, the webhook on the events that replace a password), each secret readable by one role only, and CloudTrail recording every read (ADR 1050)
  for_each = local.ci_secrets
  provider = aws.shared

  name        = each.key
  description = each.value.description
  kms_key_id  = aws_kms_key.ci_secrets.arn

  lifecycle {
    prevent_destroy = true
  }
}

# Within one account an IAM Allow is enough without a resource policy, so each secret
# denies its value to every principal but its one reader
data "aws_iam_policy_document" "ci_secret" {
  for_each = local.ci_secrets
  provider = aws.shared

  statement {
    sid       = "Reader"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [each.value.reader]
    }
  }

  statement {
    sid       = "DenyEveryoneElse"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "ArnNotEquals"
      variable = "aws:PrincipalArn"
      values   = [each.value.reader]
    }
  }
}

resource "aws_secretsmanager_secret_policy" "ci" {
  for_each = local.ci_secrets
  provider = aws.shared

  secret_arn = aws_secretsmanager_secret.ci[each.key].arn
  policy     = data.aws_iam_policy_document.ci_secret[each.key].json

  depends_on = [module.roles_shared]
}

# The roles' own half: each reads only its own secrets
data "aws_iam_policy_document" "ci_secrets_access" {
  for_each = toset(["plan", "apply"])
  provider = aws.shared

  statement {
    sid     = "OwnSecrets"
    actions = ["secretsmanager:GetSecretValue"]
    resources = [for name, s in local.ci_secrets : "${aws_secretsmanager_secret.ci[name].arn}"
    if s.reader == (each.key == "plan" ? local.shared_plan_role : local.shared_apply_role)]
  }

  statement {
    sid       = "SecretsKey"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.ci_secrets.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "ci_secrets_shared" {
  for_each = toset(["plan", "apply"])
  provider = aws.shared

  name   = "ci-secrets"
  role   = each.key == "plan" ? module.roles_shared.plan_role_name : module.roles_shared.apply_role_name
  policy = data.aws_iam_policy_document.ci_secrets_access[each.key].json
}
