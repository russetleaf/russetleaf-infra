# This program is licensed under the terms of the GNU General Public License v3.0.
#
# The organization's security services root, checked on a plan with mocked AWS and
# random providers, so the test needs no credentials, no state and no passphrase from
# Secrets Manager. It checks the Kubernetes audit bucket's policy (k8s-audit.tf): each
# writer is held to its own prefix, and the demo cluster's Firehose role in
# russetleaf-aws is admitted by aws:PrincipalArn under the account principal, whether or
# not it exists (improvement I1-185; option A of the step 1.4 spec's pending decision).
# The policy's statements are checked from the policy document's own inputs, which
# mocking leaves as written. The IDs below are made up.

mock_provider "aws" {
  alias = "mgmt"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "security"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "logs"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "shared"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "onprem"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "backup"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "aws" {
  alias = "policytest"

  # A mocked policy document or ARN would be a random string, which the IAM, KMS,
  # S3 and SNS resources refuse
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  mock_data "aws_organizations_organization" {
    defaults = {
      id    = "o-exampleorg1"
      roots = [{ id = "r-abcd", arn = "arn:aws:organizations::111111111111:root/o-exampleorg1/r-abcd", name = "Root", policy_types = [] }]
    }
  }
  mock_data "aws_organizations_organizational_units" {
    defaults = {
      children = [{ id = "ou-abcd-policystg", arn = "arn:aws:organizations::111111111111:ou/o-exampleorg1/ou-abcd-policystg", name = "Policy Staging" }]
    }
  }
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
  mock_resource "aws_iam_service_linked_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111111111111:mocked"
    }
  }
}

mock_provider "random" {}

# A mocked ARN would be a random string
override_resource {
  target = aws_s3_bucket.k8s_audit
  values = {
    arn = "arn:aws:s3:::rl-org-k8s-audit-abcd1234"
  }
}

variables {
  state_passphrase = "0123456789012345678901234567890123456789012345678901234567890123"
  account_ids = {
    mgmt       = "111111111111"
    shared     = "222222222222"
    onprem     = "333333333333"
    security   = "444444444444"
    logs       = "555555555555"
    backup     = "666666666666"
    policytest = "777777777777"
    aws        = "888888888888"
  }
  slack_team_id = "T00000000"
  slack_channel_ids = {
    security = "C00000000"
    critical = "C00000000"
  }
}

run "k8s_audit_bucket_policy" {
  command = plan

  assert {
    condition = one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "OnpremWriterPutsAuditLog"
      ]).resources == toset(["arn:aws:s3:::rl-org-k8s-audit-abcd1234/rl-onprem/*"]) && one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "OnpremWriterPutsAuditLog"
    ]).actions == toset(["s3:PutObject"])
    error_message = "The on-premises writer still puts objects under rl-onprem/ only."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement :
      one(s.principals).identifiers == toset(["arn:aws:iam::888888888888:root"]) &&
      one(s.condition).test == "ArnEquals" &&
      one(s.condition).variable == "aws:PrincipalArn" &&
      one(s.condition).values == tolist(["arn:aws:iam::888888888888:role/rl-aws-eks-audit-firehose"])
      if contains(["AwsFirehoseReadsBucket", "AwsFirehosePutsAuditLog"], coalesce(s.sid, "-"))
    ])
    error_message = "The demo cluster's Firehose role is admitted through russetleaf-aws's account principal, held to rl-aws-eks-audit-firehose by aws:PrincipalArn, so the policy applies whether or not the role exists."
  }

  assert {
    condition = one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "AwsFirehosePutsAuditLog"
      ]).resources == toset(["arn:aws:s3:::rl-org-k8s-audit-abcd1234/rl-aws/*"]) && one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "AwsFirehosePutsAuditLog"
    ]).actions == toset(["s3:AbortMultipartUpload", "s3:PutObject"])
    error_message = "The Firehose role writes objects under rl-aws/ only, with the object actions of its own policy."
  }

  assert {
    condition = one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "AwsFirehoseReadsBucket"
      ]).resources == toset(["arn:aws:s3:::rl-org-k8s-audit-abcd1234"]) && one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "AwsFirehoseReadsBucket"
    ]).actions == toset(["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketMultipartUploads"])
    error_message = "The Firehose role gets on the bucket only the bucket-level actions of its own policy."
  }

  assert {
    condition = length([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if coalesce(s.effect, "Allow") == "Allow"
    ]) == 3
    error_message = "The bucket policy allows only the on-premises writer and the two Firehose statements."
  }

  assert {
    condition = one([
      for s in data.aws_iam_policy_document.k8s_audit_bucket.statement : s
      if s.sid == "DenyInsecureTransport"
    ]).effect == "Deny"
    error_message = "The bucket still refuses requests without TLS."
  }
}
