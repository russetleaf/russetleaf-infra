# Security Hub CSPM (Phase 1 step 2.1b spec, decision 11). The standards and controls
# are set by the declarative Organizations policy SecurityHubCspmStandards, whose content is
# policies/securityhub-cspm.json: FSBP v1.0.0 and CIS AWS Foundations v5.0.0 in every
# account and both Regions, S3.20, S3.22 and S3.23 off (decision 10), and CloudTrail.5,
# IAM.7, IAM.15, IAM.16, Inspector.1-4, Macie.1 and SecretsManager.1 off (decision 12), and in us-west-2
# also the controls that evaluate global resources, and IAM.18, so they run once, in us-east-1
# ("you should also disable controls that involve global resources in all Regions
# except the Region that records global resources"). An override "fully replaces the
# default configuration for that Region", so it repeats the standards.
#
# Until the AWS provider accepts SECURITYHUB_CSPM_POLICY (improvement I1-27), the AWS
# CLI enables the policy type, creates the policy from that file and attaches it to the
# root (README, "Until I1-27"); OpenTofu then adopts them with import blocks.

# Cross-Region aggregation into us-east-1: "A declarative policy doesn't manage
# cross-Region aggregation"
resource "aws_securityhub_finding_aggregator" "this" {
  provider = aws.security

  linking_mode      = "SPECIFIED_REGIONS"
  specified_regions = ["us-west-2"]
}
