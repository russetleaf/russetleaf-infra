# Resource control policies: the data perimeter (ADR 1019). They start from AWS's
# examples (github.com/aws-samples/data-perimeter-policy-examples, identity_perimeter_rcp;
# github.com/aws-samples/resource-control-policy-examples, HTTPS only), limited to
# the services the design uses: S3, STS, KMS, SQS, Secrets Manager, CloudWatch Logs,
# SNS and EventBridge. RCPs never apply to the management account. A target holds at
# most four RCPs besides RCPFullAWSAccess, which AWS attaches and which cannot be
# detached. Attached to the Policy Staging OU first, as the SCPs are.

locals {
  # The russetleaf GitHub organization's ID. Its repositories use GitHub's immutable
  # OIDC subject format (repositories created after 2026-07-15), so every token's sub
  # starts with repo:russetleaf@<organization ID>/<repo>@<repository ID>. Read it with:
  # gh api repos/russetleaf/russetleaf-infra/actions/oidc/customization/sub
  github_org_id = "356014208"

  resource_control_policies = {
    # Only the Organization's identities, AWS services, and GitHub Actions runs in
    # the russetleaf organization (OIDC) can reach the Organization's resources.
    # Identity Center's SAML sign-in is left to the SCP that protects its provider.
    identity_perimeter = {
      name        = "IdentityPerimeter"
      description = "Only the Organization's identities, AWS services and the project's GitHub Actions reach its resources"
      file        = "rcp-identity-perimeter.json.tftpl"
    }
    # AWS services reach the resources only on the Organization's behalf
    confused_deputy = {
      name        = "ConfusedDeputyProtection"
      description = "AWS services reach the Organization's resources only on its behalf"
      file        = "rcp-confused-deputy.json.tftpl"
    }
    # TLS for every request to those services
    secure_transport = {
      name        = "SecureTransport"
      description = "Denies requests to the Organization's resources without TLS"
      file        = "rcp-secure-transport.json"
    }
  }
}

resource "aws_organizations_policy" "rcp" {
  for_each = local.resource_control_policies

  name        = each.value.name
  description = each.value.description
  type        = "RESOURCE_CONTROL_POLICY"
  # The Organization's ID comes from the state, not the repo; minified, as AWS limits
  # an RCP to 5,120 characters, whitespace included
  content = jsonencode(jsondecode(templatefile("${path.module}/policies/${each.value.file}", {
    org_id        = aws_organizations_organization.this.id
    github_org_id = local.github_org_id
  })))

  depends_on = [aws_organizations_organization.this]
}

resource "aws_organizations_policy_attachment" "rcp_policy_staging" {
  for_each = aws_organizations_policy.rcp

  policy_id = each.value.id
  target_id = aws_organizations_organizational_unit.this["policy_staging"].id
}
