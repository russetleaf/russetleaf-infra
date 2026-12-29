# The demo stack's apply role in russetleaf-aws (Phase 3 step 1.1 spec, decisions 1: B
# and 2: C), checked on a plan with mocked providers, so the test needs no
# credentials (each mocked provider repeats the same values, since OpenTofu's
# mock_provider has no shared source): its trust, its state access, its place in the state bucket's, keys'
# and passphrase secret's policies, and the Stack guard.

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

run "demo_apply_role" {
  command = plan

  assert {
    condition     = module.roles_aws.env_apply_role_names == { demo = "rl-aws-github-demo-apply" }
    error_message = "russetleaf-aws gets rl-aws-github-demo-apply (step 1.1 spec, decision 1: B)."
  }

  assert {
    condition     = module.roles_aws.plan_role_name == null && module.roles_aws.apply_role_name == null
    error_message = "russetleaf-aws gets no account-wide plan or apply role: one per environment, and only where a workflow uses it."
  }

  assert {
    condition     = output.audit_roles["aws"] != null
    error_message = "russetleaf-aws gets the audit role, as every member account CI reaches."
  }
}

# The demo role's trust subject is the root's input demo_apply_subject (Phase 3 step
# 1.1 spec, decision 3, pending): unset, russetleaf-infra's apply environment, as
# built; set, the private repository's, for option A
run "demo_apply_subject_default" {
  command = plan

  assert {
    condition     = module.roles_aws.env_apply_subjects["demo"] == { sub = "repo:russetleaf@356014208/russetleaf-infra@1477102231:environment:apply", repository_id = "1477102231" }
    error_message = "Without demo_apply_subject, the role trusts russetleaf-infra's apply environment."
  }
}

run "demo_apply_subject_set" {
  command = plan

  variables {
    demo_apply_subject = {
      sub_prefix    = "repo:russetleaf@356014208/russetleaf-runner-jobs@9"
      repository_id = "9"
    }
  }

  assert {
    condition     = module.roles_aws.env_apply_subjects["demo"] == { sub = "repo:russetleaf@356014208/russetleaf-runner-jobs@9:environment:apply", repository_id = "9" }
    error_message = "demo_apply_subject sets the demo role's sub and repository ID."
  }
}

run "demo_state_access" {
  command = plan

  # The role's own policy: its own state and lock read and written, the edge's state
  # read only (envs/aws reads the edge's outputs through terraform_remote_state)
  assert {
    condition = toset(one([for s in data.aws_iam_policy_document.env_state_access["aws-demo-apply"].statement : s.resources if s.sid == "OwnStateObjects"])) == toset([
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws/terraform.tfstate",
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws/terraform.tfstate.tflock",
    ])
    error_message = "The demo apply role reads and writes only envs/aws's state and lock."
  }

  assert {
    condition = one([for s in data.aws_iam_policy_document.env_state_access["aws-demo-apply"].statement : s if s.sid == "ReadEdgeState"]).actions == toset(["s3:GetObject"]) && toset(one([for s in data.aws_iam_policy_document.env_state_access["aws-demo-apply"].statement : s.resources if s.sid == "ReadEdgeState"])) == toset([
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws-edge/terraform.tfstate",
    ])
    error_message = "The demo apply role only reads the edge's state."
  }

  # The bucket policy: the role is in the list, its own objects allowed, and denied
  # writing anything but its own state, the edge's state included
  assert {
    condition = contains(flatten([for s in data.aws_iam_policy_document.state_bucket.statement : [for p in s.principals : p.identifiers] if s.sid == "CiRolesList"]),
    "arn:aws:iam::777777777777:role/rl-aws-github-demo-apply")
    error_message = "The state bucket lists the demo apply role among the CI roles."
  }

  assert {
    condition = toset(one([for s in data.aws_iam_policy_document.state_bucket.statement : s.not_resources if s.sid == "OnlyOwnStateAwsDemoApply"])) == toset([
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws/terraform.tfstate",
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws/terraform.tfstate.tflock",
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws-edge/terraform.tfstate",
    ])
    error_message = "The bucket denies the demo apply role every object but its own state and the edge's."
  }

  assert {
    condition = toset(one([for s in data.aws_iam_policy_document.state_bucket.statement : s.resources if s.sid == "ReadOnlyStateAwsDemoApply"])) == toset([
      "arn:aws:s3:::rl-org-opentofu-state-test1234/envs/aws-edge/terraform.tfstate",
      ]) && one([for s in data.aws_iam_policy_document.state_bucket.statement : s.effect if s.sid == "ReadOnlyStateAwsDemoApply"]) == "Deny" && toset(one([for s in data.aws_iam_policy_document.state_bucket.statement : s.actions if s.sid == "ReadOnlyStateAwsDemoApply"])) == toset([
      "s3:PutObject*", "s3:DeleteObject*",
    ])
    error_message = "The bucket denies the demo apply role writing or deleting the edge's state."
  }

  # The shared roles' bucket statements are unchanged
  assert {
    condition     = one([for s in data.aws_iam_policy_document.state_bucket.statement : s if s.sid == "ReadOnlyStateSharedApply"]) == null
    error_message = "Roles with no read-only state get no read-only deny statement."
  }

  # The keys and the passphrase secret
  assert {
    condition = contains(flatten([for s in data.aws_iam_policy_document.state_key.statement : [for p in s.principals : p.identifiers] if s.sid == "CiRolesThroughS3"]),
    "arn:aws:iam::777777777777:role/rl-aws-github-demo-apply")
    error_message = "The state key lets the demo apply role use it through S3."
  }

  assert {
    condition = contains(flatten([for s in data.aws_iam_policy_document.passphrase_secret.statement : [for p in s.principals : p.identifiers] if s.sid == "CiRoles"]),
    "arn:aws:iam::777777777777:role/rl-aws-github-demo-apply")
    error_message = "The passphrase secret lets the demo apply role read it."
  }

  assert {
    condition = contains(flatten([for s in data.aws_iam_policy_document.passphrase_key.statement : [for p in s.principals : p.identifiers] if s.sid == "CiRolesThroughSecretsManager"]),
    "arn:aws:iam::777777777777:role/rl-aws-github-demo-apply")
    error_message = "The passphrase key lets the demo apply role decrypt through Secrets Manager."
  }

  assert {
    condition     = aws_iam_role_policy.state_access_aws["aws-demo-apply"].role == "rl-aws-github-demo-apply"
    error_message = "The state access policy is attached to the demo apply role."
  }
}

run "stack_guard" {
  command = plan

  assert {
    condition     = aws_iam_role_policy.stack_guard["demo"].role == "rl-aws-github-demo-apply" && aws_iam_role_policy.stack_guard["demo"].name == "stack-guard"
    error_message = "The demo apply role carries the Stack guard."
  }

  assert {
    condition     = alltrue([for s in data.aws_iam_policy_document.stack_guard["demo"].statement : s.effect == "Deny"])
    error_message = "The Stack guard only denies; the steps that add resources add the allows."
  }

  # Never tags anything Stack=<other value>, nor changes the tag to one
  assert {
    condition = anytrue([for s in data.aws_iam_policy_document.stack_guard["demo"].statement :
      s.sid == "DenyOtherStackValue" &&
      anytrue([for c in s.condition : c.test == "ForAnyValue:StringEquals" && c.variable == "aws:TagKeys" && toset(c.values) == toset(["Stack"])]) &&
    anytrue([for c in s.condition : c.test == "StringNotEquals" && c.variable == "aws:RequestTag/Stack" && toset(c.values) == toset(["demo"])])])
    error_message = "The demo apply role may set the Stack tag to demo only."
  }

  # Never removes the Stack tag
  assert {
    condition = anytrue([for s in data.aws_iam_policy_document.stack_guard["demo"].statement :
      s.sid == "DenyStackTagRemoval" &&
    anytrue([for c in s.condition : c.test == "ForAnyValue:StringEquals" && c.variable == "aws:TagKeys" && toset(c.values) == toset(["Stack"])])])
    error_message = "The demo apply role may not remove the Stack tag."
  }

  # Never changes the tags of the other stack's resources
  assert {
    condition = anytrue([for s in data.aws_iam_policy_document.stack_guard["demo"].statement :
      s.sid == "DenyTaggingOtherStack" &&
    anytrue([for c in s.condition : c.test == "StringEquals" && c.variable == "aws:ResourceTag/Stack" && toset(c.values) == toset(["edge"])])])
    error_message = "The demo apply role may not change the edge's resources' tags."
  }

  assert {
    condition = alltrue([for a in ["ec2:CreateTags", "ec2:DeleteTags", "tag:TagResources", "tag:UntagResources"] :
    contains(flatten([for s in data.aws_iam_policy_document.stack_guard["demo"].statement : tolist(s.actions) if s.sid == "DenyTaggingOtherStack"]), a)])
    error_message = "The Stack guard covers EC2's and the Tagging API's tag actions."
  }

  # The services the stacks use: Firehose and CloudWatch alarms (demo); S3, CloudFront,
  # WAF, Route 53 and ACM (edge, whose resources the demo role may not retag)
  assert {
    condition = alltrue([for a in [
      "firehose:TagDeliveryStream", "cloudwatch:TagResource",
      "s3:TagResource", "s3:PutBucketTagging", "cloudfront:TagResource", "wafv2:TagResource",
      "route53:ChangeTagsForResource", "acm:AddTagsToCertificate",
      ] :
    contains(flatten([for s in data.aws_iam_policy_document.stack_guard["demo"].statement : tolist(s.actions) if s.sid == "DenyOtherStackValue"]), a)])
    error_message = "The Stack guard's tag actions cover Firehose, CloudWatch, S3, CloudFront, WAF, Route 53 and ACM."
  }

  assert {
    condition = alltrue([for a in [
      "firehose:UntagDeliveryStream", "cloudwatch:UntagResource",
      "s3:UntagResource", "cloudfront:UntagResource", "wafv2:UntagResource",
      "route53:ChangeTagsForResource", "acm:RemoveTagsFromCertificate",
      ] :
    contains(flatten([for s in data.aws_iam_policy_document.stack_guard["demo"].statement : tolist(s.actions) if s.sid == "DenyStackTagRemoval"]), a)])
    error_message = "The Stack guard's untag actions cover Firehose, CloudWatch, S3, CloudFront, WAF, Route 53 and ACM."
  }

  assert {
    condition = alltrue([for a in [
      "firehose:TagDeliveryStream", "firehose:UntagDeliveryStream",
      "cloudwatch:TagResource", "cloudwatch:UntagResource",
      "s3:TagResource", "s3:UntagResource", "s3:PutBucketTagging",
      "cloudfront:TagResource", "cloudfront:UntagResource",
      "wafv2:TagResource", "wafv2:UntagResource",
      "route53:ChangeTagsForResource",
      "acm:AddTagsToCertificate", "acm:RemoveTagsFromCertificate",
      ] :
    contains(flatten([for s in data.aws_iam_policy_document.stack_guard["demo"].statement : tolist(s.actions) if s.sid == "DenyTaggingOtherStack"]), a)])
    error_message = "The demo apply role may not change the tags of the edge's S3, CloudFront, WAF, Route 53 and ACM resources."
  }
}

# The final-snapshot housekeeping's grant (Phase 3 step 1.6 spec, decision 4)
run "snapshot_prune" {
  command = plan

  assert {
    condition     = aws_iam_role_policy.snapshot_prune.role == "rl-aws-github-demo-apply" && aws_iam_role_policy.snapshot_prune.name == "snapshot-prune"
    error_message = "The demo apply role carries the snapshot-prune policy."
  }

  assert {
    condition     = length(data.aws_iam_policy_document.snapshot_prune.statement) == 2 && alltrue([for s in data.aws_iam_policy_document.snapshot_prune.statement : s.effect == "Allow"])
    error_message = "The snapshot-prune policy has exactly its two allows."
  }

  # Deletes only the final snapshots, in russetleaf-aws's us-east-1, the account from
  # var.account_ids
  assert {
    condition = anytrue([for s in data.aws_iam_policy_document.snapshot_prune.statement :
      s.sid == "DeleteFinalSnapshots" &&
      toset(s.actions) == toset(["rds:DeleteDBSnapshot"]) &&
    toset(s.resources) == toset(["arn:aws:rds:us-east-1:777777777777:snapshot:rl-aws-wordpress-final-*"])])
    error_message = "rds:DeleteDBSnapshot is granted on rl-aws-wordpress-final-* snapshots in russetleaf-aws's us-east-1 only."
  }

  # Lists snapshots in us-east-1 only
  assert {
    condition = anytrue([for s in data.aws_iam_policy_document.snapshot_prune.statement :
      s.sid == "ListSnapshots" &&
      toset(s.actions) == toset(["rds:DescribeDBSnapshots"]) &&
      toset(s.resources) == toset(["*"]) &&
    anytrue([for c in s.condition : c.test == "StringEquals" && c.variable == "aws:RequestedRegion" && toset(c.values) == toset(["us-east-1"])])])
    error_message = "rds:DescribeDBSnapshots is granted on * only with aws:RequestedRegion us-east-1."
  }
}
