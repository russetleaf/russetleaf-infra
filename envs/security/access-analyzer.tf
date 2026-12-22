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

# Expected external access, archived rather than left open: the roles IAM Identity
# Center's SAML provider trusts (the permission sets) and those the GitHub OIDC provider
# trusts (step 2.1's CI roles). "If the access identified in the finding is expected,
# you can archive the finding"; isPublic false keeps any public finding out of the
# rules. A rule archives only new findings; the existing ones were archived with
# ApplyArchiveRule (2026-12-22).
locals {
  analyzer_archive_rules = {
    identity-center-saml = "saml-provider/AWSSSO_"
    github-oidc          = "oidc-provider/token.actions.githubusercontent.com"
  }
}

resource "aws_accessanalyzer_archive_rule" "expected" {
  for_each = {
    for pair in setproduct(local.regions, keys(local.analyzer_archive_rules)) :
    "${pair[0]}/${pair[1]}" => { region = pair[0], name = pair[1], principal = local.analyzer_archive_rules[pair[1]] }
  }
  provider = aws.security

  region        = each.value.region
  analyzer_name = aws_accessanalyzer_analyzer.org[each.value.region].analyzer_name
  rule_name     = "rl-org-${each.value.name}"

  filter {
    criteria = "principal.Federated"
    contains = [each.value.principal]
  }

  filter {
    criteria = "isPublic"
    eq       = ["false"]
  }
}
