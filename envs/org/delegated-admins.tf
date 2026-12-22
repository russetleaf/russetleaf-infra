# Security Tooling as the delegated administrator (Phase 1 step 2.0 spec; AWS SRA:
# "The Security Tooling account serves as the administrator account for security
# services that are managed in an administrator/member structure"). Registration only:
# the services themselves (the organization trail, Config's aggregator and rules,
# Access Analyzer's analyzers) are set up from Security Tooling in step 2.1b.
#
# GuardDuty and Security Hub CSPM are registered in step 2.1b (decision log,
# 2026-12-19), at the end of this file: their registration APIs also switch the service
# on in the delegated administrator account ("It also enables Security Hub CSPM in the
# current AWS Region for the delegated administrator account"; for GuardDuty,
# "GuardDuty gets enabled automatically only in the current AWS Region").
#
# Each registration needs its service's trusted access first (organization.tf):
# "You attempted to register a delegated administrator before you enabled service
# access" otherwise.

locals {
  security_tooling_id = aws_organizations_account.this["russetleaf-security-tooling"].id
}

# CloudTrail through its own API rather than Organizations': "When you add a delegated
# administrator using the AWS Organizations CLI or API operation, CloudTrail
# service-linked roles won't be created automatically". No trail changes: "Adding a
# delegated administrator does not alter the management or operation of the
# organization's trails or event data stores."
resource "aws_cloudtrail_organization_delegated_admin_account" "security_tooling" {
  account_id = local.security_tooling_id

  depends_on = [aws_organizations_organization.this]
}

# Config needs both principals: config-multiaccountsetup.amazonaws.com for rules and
# conformance packs across the Organization, config.amazonaws.com for the aggregator.
# Access Analyzer: "you must use AWS Organizations APIs to ... register the member
# account as a delegated administrator". Neither creates a recorder or an analyzer,
# so neither costs anything until step 2.1b.
resource "aws_organizations_delegated_administrator" "security_tooling" {
  for_each = toset([
    "access-analyzer.amazonaws.com",
    "config-multiaccountsetup.amazonaws.com",
    "config.amazonaws.com",
  ])

  account_id        = local.security_tooling_id
  service_principal = each.key

  depends_on = [aws_organizations_organization.this]
}

# --- Step 2.1b: GuardDuty and Security Hub CSPM, in both Regions ---
#
# Each service's own API, from the management account, one Region at a time:
# "The following AWS CLI command designates a delegated GuardDuty administrator account
# for your current Region only", and Security Hub CSPM "sets the delegated
# administrator in the current AWS Region only". Security Hub CSPM must be designated
# through its own API: "Designating the delegated Security Hub CSPM administrator with
# Organizations APIs doesn't reflect in Security Hub CSPM." Both also enable their
# service's trusted access, which organization.tf lists so it is not removed again.

locals {
  security_regions = toset(["us-east-1", "us-west-2"])
}

resource "aws_guardduty_organization_admin_account" "security_tooling" {
  for_each = local.security_regions

  region           = each.key
  admin_account_id = local.security_tooling_id

  depends_on = [aws_organizations_organization.this]
}

resource "aws_securityhub_organization_admin_account" "security_tooling" {
  for_each = local.security_regions

  region           = each.key
  admin_account_id = local.security_tooling_id

  depends_on = [aws_organizations_organization.this]
}
