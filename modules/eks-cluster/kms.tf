# The Secrets key, alias/rl-<site>-eks-secrets (ADR 3004): envelope encryption of the
# cluster's Secrets. Created with the cluster and scheduled for deletion, after the
# minimum waiting period, when the demo stack is destroyed (step 1.4 spec, "Secrets
# key"). The custodians administer it and never use it; the cluster role uses it.
#
# Pending the operator, decision 5 of the step 1.4 spec: AWS's "Encrypt Kubernetes
# secrets with KMS" page says "make sure that the kms:DescribeKey and kms:CreateGrant
# actions are permitted on the policy for the principal that calls the create-cluster
# API", which the spec's "use only to the cluster role" does not include. The
# CreatorGrants statement below gives that grant to var.cluster_creator_arns (the CI
# apply role) in the form var.cluster_creator_grant sets; its default, via-eks, is the
# spec's recommendation (B), labelled pending until the operator answers.
#
# Whether the CI apply role is one of var.key_administrator_arns is also pending the
# operator: decision 10 of the step 1.4 spec.

locals {
  # The CreatorGrants statement's conditions by var.cluster_creator_grant: AWS says
  # kms:GrantIsForAWSResource "is not supported for the CreateCluster action", so the
  # grant is limited to this account's callers (A), and through EKS as well (B)
  creator_grant_conditions = var.cluster_creator_grant == "none" ? {} : merge(
    { "kms:CallerAccount" = local.account_id },
    var.cluster_creator_grant == "via-eks" ? { "kms:ViaService" = "eks.${local.region}.amazonaws.com" } : {},
  )
  creator_grant_statements = var.cluster_creator_grant == "none" ? [] : [var.cluster_creator_arns]

  # Administration only: no Encrypt, Decrypt, ReEncrypt, GenerateDataKey or
  # CreateGrant, so the custodians cannot use the key (ADR 1043), as the other
  # modules' keys
  key_admin_actions = [
    "kms:CancelKeyDeletion",
    "kms:CreateAlias",
    "kms:DeleteAlias",
    "kms:DescribeKey",
    "kms:DisableKey",
    "kms:DisableKeyRotation",
    "kms:EnableKey",
    "kms:EnableKeyRotation",
    "kms:GetKeyPolicy",
    "kms:GetKeyRotationStatus",
    "kms:ListAliases",
    "kms:ListGrants",
    "kms:ListKeyPolicies",
    "kms:ListResourceTags",
    "kms:PutKeyPolicy",
    "kms:RetireGrant",
    "kms:RevokeGrant",
    "kms:RotateKeyOnDemand",
    "kms:ScheduleKeyDeletion",
    "kms:TagResource",
    "kms:UntagResource",
    "kms:UpdateAlias",
    "kms:UpdateKeyDescription",
  ]
}

data "aws_iam_policy_document" "secrets_key" {
  # checkov:skip=CKV_AWS_109:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_111:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  # checkov:skip=CKV_AWS_356:A key policy's Resource "*" means this key only; access is limited by the principals and conditions
  statement {
    sid       = "CustodiansAdminister"
    actions   = local.key_admin_actions
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.key_administrator_arns
    }
  }

  # The cluster role encrypts and decrypts Secrets' data keys
  statement {
    sid = "ClusterRoleUses"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:ListGrants",
    ]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.cluster.arn]
    }
  }

  # Pending the operator (see the header): the creator's grant for CreateCluster,
  # decision 5 of the step 1.4 spec; left out when var.cluster_creator_grant is none
  dynamic "statement" {
    for_each = local.creator_grant_statements
    content {
      sid       = "CreatorGrants"
      actions   = ["kms:CreateGrant", "kms:DescribeKey"]
      resources = ["*"]
      principals {
        type        = "AWS"
        identifiers = statement.value
      }
      dynamic "condition" {
        for_each = local.creator_grant_conditions
        content {
          test     = "StringEquals"
          variable = condition.key
          values   = [condition.value]
        }
      }
    }
  }
}

resource "aws_kms_key" "secrets" {
  description             = "EKS Secrets envelope encryption (${local.name})"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.secrets_key.json
  tags                    = var.tags
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/${local.site_prefix}-eks-secrets"
  target_key_id = aws_kms_key.secrets.key_id
}
