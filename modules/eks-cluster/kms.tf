# The Secrets key, alias/rl-<site>-eks-secrets (ADR 3004): envelope encryption of the
# cluster's Secrets. Created with the cluster and scheduled for deletion, after the
# minimum waiting period, when the demo stack is destroyed (step 1.4 spec, "Secrets
# key"). The custodians administer it and never use it; the cluster role uses it.
#
# The creator's grant, decision 5 of the step 1.4 spec (decided 2026-12-29: B): AWS's
# "Encrypt Kubernetes secrets with KMS" page says "make sure that the kms:DescribeKey
# and kms:CreateGrant actions are permitted on the policy for the principal that calls
# the create-cluster API". The CreatorGrants statement below gives that grant to
# var.cluster_creator_arns (the CI apply role, rl-aws-github-demo-apply), limited by
# kms:CallerAccount and by kms:ViaService eks.<region>.amazonaws.com, as AWS KMS's
# least-privilege page limits kms:CreateGrant. If the first apply shows that
# CreateCluster's grant does not come through EKS, the fallback is option A: the
# kms:ViaService condition removed, kms:CallerAccount kept.
#
# Whether the CI apply role is one of var.key_administrator_arns is also pending the
# operator: decision 10 of the step 1.4 spec.

locals {
  # The CreatorGrants statement's conditions: AWS says kms:GrantIsForAWSResource "is
  # not supported for the CreateCluster action", so the grant is limited to this
  # account's callers and to requests made through EKS (decision 5, B)
  creator_grant_conditions = tomap({
    "kms:CallerAccount" = local.account_id
    "kms:ViaService"    = "eks.${local.region}.amazonaws.com"
  })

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
  # checkov:skip=CKV_AWS_109:Requirement: a KMS key policy must name Resource "*", which in a key policy means the key it is attached to and no other; used only for the key policy of the Secrets key alias/rl-<site>-eks-secrets. Limits: each statement names its principals (the custodians in var.key_administrator_arns with administration actions only, no use of the key; the cluster role with Encrypt, Decrypt, DescribeKey and ListGrants; var.cluster_creator_arns with CreateGrant and DescribeKey only, under kms:CallerAccount and kms:ViaService eks.<region>.amazonaws.com), and the key is deleted with the demo stack
  # checkov:skip=CKV_AWS_111:Requirement: a KMS key policy must name Resource "*", which in a key policy means the key it is attached to and no other; used only for the key policy of the Secrets key alias/rl-<site>-eks-secrets. Limits: each statement names its principals (the custodians in var.key_administrator_arns with administration actions only, no use of the key; the cluster role with Encrypt, Decrypt, DescribeKey and ListGrants; var.cluster_creator_arns with CreateGrant and DescribeKey only, under kms:CallerAccount and kms:ViaService eks.<region>.amazonaws.com), and the key is deleted with the demo stack
  # checkov:skip=CKV_AWS_356:Requirement: a KMS key policy must name Resource "*", which in a key policy means the key it is attached to and no other; used only for the key policy of the Secrets key alias/rl-<site>-eks-secrets. Limits: each statement names its principals (the custodians in var.key_administrator_arns with administration actions only, no use of the key; the cluster role with Encrypt, Decrypt, DescribeKey and ListGrants; var.cluster_creator_arns with CreateGrant and DescribeKey only, under kms:CallerAccount and kms:ViaService eks.<region>.amazonaws.com), and the key is deleted with the demo stack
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

  # The creator's grant for CreateCluster (see the header), decision 5 of the step 1.4
  # spec, decided 2026-12-29: B
  statement {
    sid       = "CreatorGrants"
    actions   = ["kms:CreateGrant", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = var.cluster_creator_arns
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
