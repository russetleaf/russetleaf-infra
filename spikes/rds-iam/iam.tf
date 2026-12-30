# The test pods' roles, through EKS Pod Identity, in the temporary namespace
# wordpress-test (naming standard, temporary test namespaces):
#
# - rl-aws-rds-iam-test (service account rds-iam-test): rds-db:connect as wordpress
#   through the proxy only, as WordPress's own role will have (step 1.7).
# - rl-aws-db-setup-secrets (service account db-setup-test): reads the master user's
#   secret, to create the wordpress user with the AWS authentication plugin, as step
#   3.1's db-setup Job will. It takes the name of step 1.7's db-setup role because the
#   secrets key's policy lets that name decrypt (envs/aws-edge,
#   secrets_key_reader_role_names); the spike and the demo stack never run together.
#   PENDING the operator: reusing the production name is a grant of the secrets key,
#   the step 1.6 spec's pending decision 1 of 3 on the RDS IAM spike's access to the
#   secrets key (recommendation B: a role of its own, rl-aws-db-setup-test, a reader
#   of the key for the sitting only). The name stays until the operator answers.

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  namespace  = "wordpress-test"

  rds_iam_test_dbuser_arn = "arn:aws:rds-db:us-east-1:${local.account_id}:dbuser:${module.db.proxy_resource_id}/wordpress"
}

# PENDING the operator: both roles' trust admits pods.eks.amazonaws.com with
# aws:SourceAccount only, so any Pod Identity association in russetleaf-aws can give
# either role, rl-aws-db-setup-secrets included, to another workload. Step 1.4
# decision 6 (A, decided 2026-12-29) requires the session tags eks-cluster-name,
# kubernetes-namespace and kubernetes-service-account in the trust of the cluster's own
# Pod Identity roles; whether the spike's roles follow it is the step 1.6 spec's
# pending decision 3 of 3 on the RDS IAM spike's access to the secrets key (the
# spike roles' trust), raised with decision 1 of 3 there (the reuse of the production
# name rl-aws-db-setup-secrets). Built as its option A until the operator answers.
# Also pending with it: the condition is aws:SourceAccount, where step 0.2's decision
# 2 (A, decided) gives the cluster's Pod Identity roles aws:SourceOrgId; the spike's
# trust is changed once decision 3 is answered.
data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "rds_iam_test" {
  name               = "rl-aws-rds-iam-test"
  description        = "The RDS IAM spike's test pod: logs in to the proxy as wordpress with an IAM token; destroyed with the spike"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

data "aws_iam_policy_document" "rds_iam_test" {
  statement {
    sid       = "ConnectThroughProxyAsWordpress"
    actions   = ["rds-db:connect"]
    resources = [local.rds_iam_test_dbuser_arn]
  }
}

resource "aws_iam_role_policy" "rds_iam_test" {
  name   = "rl-aws-rds-iam-test"
  role   = aws_iam_role.rds_iam_test.id
  policy = data.aws_iam_policy_document.rds_iam_test.json
}

resource "aws_eks_pod_identity_association" "rds_iam_test" {
  cluster_name    = var.cluster_name
  namespace       = local.namespace
  service_account = "rds-iam-test"
  role_arn        = aws_iam_role.rds_iam_test.arn
}

resource "aws_iam_role" "db_setup" {
  name               = "rl-aws-db-setup-secrets"
  description        = "The RDS IAM spike's setup pod: reads the master user's secret to create the wordpress user; destroyed with the spike"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

data "aws_iam_policy_document" "db_setup" {
  statement {
    sid       = "ReadMasterSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [module.db.master_user_secret_arn]
  }

  # Its key, alias/rl-aws-secrets, only to decrypt that secret through Secrets
  # Manager (decision 7, B)
  statement {
    sid       = "DecryptMasterSecret"
    actions   = ["kms:Decrypt"]
    resources = [var.secrets_kms_key_arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.us-east-1.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "kms:EncryptionContext:SecretARN"
      values   = [module.db.master_user_secret_arn]
    }
  }
}

resource "aws_iam_role_policy" "db_setup" {
  name   = "rl-aws-db-setup-secrets"
  role   = aws_iam_role.db_setup.id
  policy = data.aws_iam_policy_document.db_setup.json
}

resource "aws_eks_pod_identity_association" "db_setup" {
  cluster_name    = var.cluster_name
  namespace       = local.namespace
  service_account = "db-setup-test"
  role_arn        = aws_iam_role.db_setup.arn
}
