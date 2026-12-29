# The Stack guard on russetleaf-aws's apply roles (Phase 3 step 1.1 spec, "Keeping
# each apply role to its own stack"): every resource carries Stack=edge or Stack=demo
# through its root module's default_tags (plan step 0.2), and each apply role may
# neither set the tag to another value, nor remove it, nor change the tags of the
# other stack's resources. Explicit denies, so no allow that a later step adds can
# override them. The allows themselves (create only with aws:RequestTag/Stack equal to
# the role's stack, change and delete only with aws:ResourceTag/Stack equal to it) are
# added by the steps that add the resources (steps 1.2 to 1.7), with each action that
# has no tag condition key scoped by ARN instead and listed there.
#
# The tag actions are listed per service, for the services both stacks use: the demo
# stack's (plan steps 1.3 to 1.7, including Firehose and CloudWatch alarms) and the
# edge's (step 1.2: S3, CloudFront, WAF, Route 53 and ACM, so the demo role cannot
# retag the edge's resources); a step that adds a service adds its tag actions here,
# and Access Analyzer's validate-policy checks every name before the apply. Route 53's
# one tag action, ChangeTagsForResource, both adds and removes tags; S3's
# DeleteBucketTagging is authorized by s3:PutBucketTagging.

locals {
  stack_tag_actions = [
    "acm:AddTagsToCertificate",
    "cloudfront:TagResource",
    "cloudwatch:TagResource",
    "ec2:CreateTags",
    "eks:TagResource",
    "elasticache:AddTagsToResource",
    "elasticloadbalancing:AddTags",
    "events:TagResource",
    "firehose:TagDeliveryStream",
    "iam:TagInstanceProfile",
    "iam:TagOpenIDConnectProvider",
    "iam:TagPolicy",
    "iam:TagRole",
    "kms:TagResource",
    "logs:TagLogGroup",
    "logs:TagResource",
    "rds:AddTagsToResource",
    "route53:ChangeTagsForResource",
    "route53resolver:TagResource",
    "s3:PutBucketTagging",
    "s3:TagResource",
    "secretsmanager:TagResource",
    "sqs:TagQueue",
    "tag:TagResources",
    "wafv2:TagResource",
  ]

  stack_untag_actions = [
    "acm:RemoveTagsFromCertificate",
    "cloudfront:UntagResource",
    "cloudwatch:UntagResource",
    "ec2:DeleteTags",
    "eks:UntagResource",
    "elasticache:RemoveTagsFromResource",
    "elasticloadbalancing:RemoveTags",
    "events:UntagResource",
    "firehose:UntagDeliveryStream",
    "iam:UntagInstanceProfile",
    "iam:UntagOpenIDConnectProvider",
    "iam:UntagPolicy",
    "iam:UntagRole",
    "kms:UntagResource",
    "logs:UntagLogGroup",
    "logs:UntagResource",
    "rds:RemoveTagsFromResource",
    "route53:ChangeTagsForResource",
    "route53resolver:UntagResource",
    "s3:UntagResource",
    "secretsmanager:UntagResource",
    "sqs:UntagQueue",
    "tag:UntagResources",
    "wafv2:UntagResource",
  ]

  # Each apply role's stack and the other stack's value; the edge's apply role gets
  # its entry when it is created
  stack_guards = {
    demo = { other = "edge" }
  }
}

data "aws_iam_policy_document" "stack_guard" {
  for_each = local.stack_guards
  provider = aws.aws

  # Never Stack=<another value>, on a new resource or an existing one
  statement {
    sid       = "DenyOtherStackValue"
    effect    = "Deny"
    actions   = local.stack_tag_actions
    resources = ["*"]
    condition {
      test     = "ForAnyValue:StringEquals"
      variable = "aws:TagKeys"
      values   = ["Stack"]
    }
    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestTag/Stack"
      values   = [each.key]
    }
  }

  # Never removes the Stack tag, which would take a resource out of every stack's
  # conditions
  statement {
    sid       = "DenyStackTagRemoval"
    effect    = "Deny"
    actions   = local.stack_untag_actions
    resources = ["*"]
    condition {
      test     = "ForAnyValue:StringEquals"
      variable = "aws:TagKeys"
      values   = ["Stack"]
    }
  }

  # Never changes any tag of the other stack's resources
  statement {
    sid       = "DenyTaggingOtherStack"
    effect    = "Deny"
    actions   = concat(local.stack_tag_actions, local.stack_untag_actions)
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Stack"
      values   = [each.value.other]
    }
  }
}

resource "aws_iam_role_policy" "stack_guard" {
  for_each = local.stack_guards
  provider = aws.aws

  name   = "stack-guard"
  role   = module.roles_aws.env_apply_role_names[each.key]
  policy = data.aws_iam_policy_document.stack_guard[each.key].json
}
