# The plan and apply roles' own half of their access to state and the passphrase
# (Phase 1 step 2.1 spec): the bucket policy, the bucket's key policy and the
# secret's and its key's policies are the other half, as cross-account access
# requires. One policy per account, since each account has its own provider.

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

resource "aws_iam_role_policy" "state_access_onprem" {
  provider = aws.onprem
  for_each = toset(["plan", "apply"])

  name   = "opentofu-state"
  role   = each.key == "plan" ? module.roles_onprem.plan_role_name : module.roles_onprem.apply_role_name
  policy = data.aws_iam_policy_document.state_access["onprem"].json
}

resource "aws_iam_role_policy" "state_access_security" {
  provider = aws.security
  for_each = toset(["plan", "apply"])

  name   = "opentofu-state"
  role   = each.key == "plan" ? module.roles_security.plan_role_name : module.roles_security.apply_role_name
  policy = data.aws_iam_policy_document.state_access["security"].json
}

resource "aws_iam_role_policy" "state_access_logs" {
  provider = aws.logs
  for_each = toset(["plan", "apply"])

  name   = "opentofu-state"
  role   = each.key == "plan" ? module.roles_logs.plan_role_name : module.roles_logs.apply_role_name
  policy = data.aws_iam_policy_document.state_access["logs"].json
}
