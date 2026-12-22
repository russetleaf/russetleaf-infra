# Account-level settings no Organization policy covers (Phase 1 step 2.1b spec): EBS
# encryption by default, "a Region-specific setting", in every account and both
# Regions. S3 Block Public Access is set by the S3 Organization policy in envs/org.

resource "aws_ebs_encryption_by_default" "mgmt" {
  for_each = local.regions
  provider = aws.mgmt

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "security" {
  for_each = local.regions
  provider = aws.security

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "logs" {
  for_each = local.regions
  provider = aws.logs

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "shared" {
  for_each = local.regions
  provider = aws.shared

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "onprem" {
  for_each = local.regions
  provider = aws.onprem

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "backup" {
  for_each = local.regions
  provider = aws.backup

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "policytest" {
  for_each = local.regions
  provider = aws.policytest

  region  = each.key
  enabled = true
}
