# The plan and apply roles' own half of their access to state and the passphrase
# (Phase 1 step 2.1 spec): the bucket policy, the bucket's key policy and the
# secret's and its key's policies are the other half, as cross-account access
# requires. One policy per account, since each account has its own provider. Only
# russetleaf-shared-services has account-wide plan and apply roles (github-roles.tf);
# an account whose roles return (I1-29) gets its own aws_iam_role_policy here, with
# its provider. russetleaf-aws's per-environment roles get theirs at the end.

data "aws_iam_policy_document" "state_access" {
  for_each = local.state_keys
  provider = aws.shared

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]
  }

  statement {
    sid     = "OwnStateObjects"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = flatten([for key in each.value : [
      "${local.state_bucket_arn}/${key}",
      "${local.state_bucket_arn}/${key}.tflock", # use_lockfile (OpenTofu's lockFileSuffix)
    ]])
  }

  statement {
    sid       = "StateKey"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = [aws_kms_key.state.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.us-east-1.amazonaws.com"]
    }
  }

  statement {
    sid     = "StatePassphrase"
    actions = ["secretsmanager:GetSecretValue"]
    # The secret's ARN ends in six random characters; AWS's documented wildcard for them
    resources = [
      "arn:aws:secretsmanager:us-east-1:${var.account_ids["shared"]}:secret:rl/org/opentofu/state-passphrase-??????",
      "arn:aws:secretsmanager:us-east-1:${var.account_ids["shared"]}:secret:rl/org/opentofu/state-passphrase-previous-??????",
    ]
  }

  statement {
    sid       = "StatePassphraseKey"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.passphrase.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "state_access_shared" {
  provider = aws.shared
  for_each = toset(["plan", "apply"])

  name   = "opentofu-state"
  role   = each.key == "plan" ? module.roles_shared.plan_role_name : module.roles_shared.apply_role_name
  policy = data.aws_iam_policy_document.state_access["shared"].json
}

# The per-environment roles (github-roles.tf, env_state_roles): their own state read
# and written, the state they only read, and the passphrase. Phase 3 step 1.1 spec.
data "aws_iam_policy_document" "env_state_access" {
  for_each = local.env_state_roles
  provider = aws.shared

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket_arn]
  }

  statement {
    sid       = "OwnStateObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = local.role_state_objects[each.key].objects
  }

  # envs/aws reads the edge's outputs through terraform_remote_state (plan step 1.2)
  dynamic "statement" {
    for_each = length(each.value.read_keys) > 0 ? [1] : []
    content {
      sid       = "ReadEdgeState"
      actions   = ["s3:GetObject"]
      resources = local.role_state_objects[each.key].read_objects
    }
  }

  statement {
    sid       = "StateKey"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = [aws_kms_key.state.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.us-east-1.amazonaws.com"]
    }
  }

  statement {
    sid     = "StatePassphrase"
    actions = ["secretsmanager:GetSecretValue"]
    # The secret's ARN ends in six random characters; AWS's documented wildcard for them
    resources = [
      "arn:aws:secretsmanager:us-east-1:${var.account_ids["shared"]}:secret:rl/org/opentofu/state-passphrase-??????",
      "arn:aws:secretsmanager:us-east-1:${var.account_ids["shared"]}:secret:rl/org/opentofu/state-passphrase-previous-??????",
    ]
  }

  statement {
    sid       = "StatePassphraseKey"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.passphrase.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "state_access_aws" {
  provider = aws.aws
  for_each = { for name, r in local.env_state_roles : name => r if r.account == "aws" }

  name   = "opentofu-state"
  role   = module.roles_aws.env_apply_role_names[each.value.environment]
  policy = data.aws_iam_policy_document.env_state_access[each.key].json
}
