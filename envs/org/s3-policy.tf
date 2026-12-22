# S3 Block Public Access by Organization policy (Phase 1 step 2.1b spec, decision 9):
# "These configurations override account-level settings" and the policy "Prevents
# account-level modifications when organization policies are active". Attached to the
# Policy Staging OU first, then to every OU but Policy Staging (rollout.tf), since
# step 2.0's RCP test in russetleaf-policy-test turns its account-level setting off for
# a moment.

resource "aws_organizations_policy" "s3_block_public_access" {
  name        = "BlockS3PublicAccess"
  description = "All four S3 Block Public Access settings on, at the account level (step 2.1b)"
  type        = "S3_POLICY"
  content     = file("${path.module}/policies/s3-block-public-access.json")
}

resource "aws_organizations_policy_attachment" "s3_block_public_access_policy_staging" {
  policy_id = aws_organizations_policy.s3_block_public_access.id
  target_id = aws_organizations_organizational_unit.this["policy_staging"].id
}
