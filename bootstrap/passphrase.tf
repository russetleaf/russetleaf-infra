# The state passphrase in Secrets Manager (Phase 1 step 2.1 spec, "The passphrase
# secret"; ADR 1054), for CI and for each environment's .envrc. Its own KMS key
# (decision 1), so no role that reads state objects, apart from the plan and apply
# roles, can read the passphrase that decrypts them. The value is written once,
# through a write-only argument, so it never enters this module's state.

locals {
  # The operator's Identity Center sessions in russetleaf-shared-services that may
  # read the passphrase; matched by ARN, since a principal cannot hold a wildcard
  passphrase_sso_arns = [
    "${local.sso_role_arn}_admin_*",
    "${local.sso_role_arn}_break-glass_*",
  ]
}

# --- The secret's key ---

data "aws_iam_policy_document" "passphrase_key" {
  provider = aws.shared
  # checkov:skip=CKV_AWS_109:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also keeps the key manageable when a permission set's role gets a new suffix; used only for alias/rl-org-opentofu-passphrase, the passphrase secret's own key (step 2.1 spec, decision 1; ADR 1054); limited by Decrypt for the CI roles and the operator's admin and break-glass sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), the secret's resource policy, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_111:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also keeps the key manageable when a permission set's role gets a new suffix; used only for alias/rl-org-opentofu-passphrase, the passphrase secret's own key (step 2.1 spec, decision 1; ADR 1054); limited by Decrypt for the CI roles and the operator's admin and break-glass sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), the secret's resource policy, yearly rotation and a 30-day deletion window, and prevent_destroy
  # checkov:skip=CKV_AWS_356:Requirement: in a key policy Resource "*" means "this KMS key" only (AWS KMS, key policy elements), and the AccountRoot statement (kms:*) is AWS's default statement that lets IAM in the account manage the key, since CreateKey refuses a policy that would leave it unmanageable (AWS KMS CreateKey, quoted in the Phase 3 step 1.2 spec), which also keeps the key manageable when a permission set's role gets a new suffix; used only for alias/rl-org-opentofu-passphrase, the passphrase secret's own key (step 2.1 spec, decision 1; ADR 1054); limited by Decrypt for the CI roles and the operator's admin and break-glass sessions only through Secrets Manager in us-east-1 (kms:ViaService, aws:PrincipalArn), the secret's resource policy, yearly rotation and a 30-day deletion window, and prevent_destroy
  # Keeps the key manageable if a permission set's role gets a new suffix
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
      identifiers = local.state_role_list
    }
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
  }

  # Creating the secret calls GenerateDataKey and Decrypt with the operator's admin
  # session; reading it calls Decrypt
  statement {
    sid       = "OperatorThroughSecretsManager"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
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
      values   = local.passphrase_sso_arns
    }
  }
}

resource "aws_kms_key" "passphrase" {
  provider = aws.shared

  description             = "OpenTofu state passphrase secret"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.passphrase_key.json

  depends_on = [module.roles_shared]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "passphrase" {
  provider = aws.shared

  name          = "alias/rl-org-opentofu-passphrase"
  target_key_id = aws_kms_key.passphrase.key_id
}

# --- The secret ---

resource "aws_secretsmanager_secret" "passphrase" {
  # checkov:skip=CKV2_AWS_57:Requirement: a new state passphrase means re-encrypting every state file with OpenTofu's fallback key provider (ADR 1054), which a rotation function cannot do (step 2.1b spec, decision 12: SecretsManager.1 off); used only for rl/org/opentofu/state-passphrase; limited by rotation by hand yearly and at once after a suspected leak (ADR 1061), reads only by the CI roles and the operator's admin and break-glass sessions, and its own KMS key
  provider = aws.shared

  name        = "rl/org/opentofu/state-passphrase"
  description = "Encrypts OpenTofu state and saved plans (ADR 1054)"
  kms_key_id  = aws_kms_key.passphrase.arn

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "passphrase" {
  provider = aws.shared

  secret_id                = aws_secretsmanager_secret.passphrase.id
  secret_string_wo         = var.state_passphrase
  secret_string_wo_version = 1
}

# Within one account an IAM policy's Allow is enough without this policy, so it
# denies the passphrase to every principal but the CI roles and the operator's
# admin and break-glass sessions
data "aws_iam_policy_document" "passphrase_secret" {
  provider = aws.shared
  statement {
    sid       = "CiRoles"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = local.state_role_list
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
      test     = "ArnNotLike"
      variable = "aws:PrincipalArn"
      values   = concat(local.state_role_list, local.passphrase_sso_arns)
    }
  }
}

resource "aws_secretsmanager_secret_policy" "passphrase" {
  provider = aws.shared

  secret_arn          = aws_secretsmanager_secret.passphrase.arn
  policy              = data.aws_iam_policy_document.passphrase_secret.json
  block_public_policy = true

  depends_on = [module.roles_shared]
}

# --- The previous passphrase, only during a rotation ---

# Holds the old passphrase while every state is re-encrypted with the new one (the
# OpenTofu state runbook, Part 4), and is emptied afterwards; same key and policy as
# the passphrase. Its value is put by hand from Bitwarden, never through this module's
# state, so it has no version resource here.
resource "aws_secretsmanager_secret" "passphrase_previous" {
  # checkov:skip=CKV2_AWS_57:Requirement: the secret holds the previous passphrase only while every state is re-encrypted during a rotation (ADR 1054; OpenTofu state runbook, Part 4), so it has no value of its own to rotate; used only for rl/org/opentofu/state-passphrase-previous; limited by being emptied after each rotation, and the passphrase's own key and resource policy
  provider = aws.shared

  name        = "rl/org/opentofu/state-passphrase-previous"
  description = "The previous OpenTofu state passphrase, only during a rotation (ADR 1054)"
  kms_key_id  = aws_kms_key.passphrase.arn

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_policy" "passphrase_previous" {
  provider = aws.shared

  secret_arn          = aws_secretsmanager_secret.passphrase_previous.arn
  policy              = data.aws_iam_policy_document.passphrase_secret.json
  block_public_policy = true

  depends_on = [module.roles_shared]
}
