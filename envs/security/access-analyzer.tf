# IAM Access Analyzer (Phase 1 step 2.1b spec): the organization's external-access
# analyzer, in Security Tooling as the delegated administrator ("The delegated
# administrator has permissions to create and manage analyzers within the
# organization"), in each Region, since analyzers are Regional.

resource "aws_accessanalyzer_analyzer" "org" {
  for_each = local.regions
  provider = aws.security

  region        = each.key
  analyzer_name = "rl-org-external-access"
  type          = "ORGANIZATION"
}
