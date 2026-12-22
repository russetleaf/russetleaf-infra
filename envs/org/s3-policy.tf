# S3 Block Public Access by Organization policy (Phase 1 step 2.1b spec, decision 9):
# "These configurations override account-level settings" and the policy "Prevents
# account-level modifications when organization policies are active". Tried on the
# Policy Staging OU first, then attached to the real OUs and the management account
# (rollout.tf) and taken off Policy Staging, since step 2.0's RCP test in
# russetleaf-policy-test turns that account's own setting off for a moment.

resource "aws_organizations_policy" "s3_block_public_access" {
  name        = "BlockS3PublicAccess"
  description = "All four S3 Block Public Access settings on, at the account level (step 2.1b)"
  type        = "S3_POLICY"
  content     = file("${path.module}/policies/s3-block-public-access.json")
}
