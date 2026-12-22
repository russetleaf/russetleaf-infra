# IAM.18's support role in one account: AWS's AWSSupportAccess attached to a role
# with a trusted entity ("an IAM role with one or more trusted entity"), trusting
# this account, so the operator's admin sessions can assume it to open and manage
# support cases.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_caller_identity" "this" {}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.this.account_id}:root"]
    }
  }
}

resource "aws_iam_role" "support" {
  name               = "rl-${var.account_code}-support"
  description        = "Opens and manages AWS Support cases (Security Hub CSPM IAM.18)"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy_attachment" "support" {
  role       = aws_iam_role.support.name
  policy_arn = "arn:aws:iam::aws:policy/AWSSupportAccess"
}
