# Service control policies (ADR 1019; the design's "Guardrails"). Each starts from
# AWS's example in github.com/aws-samples/service-control-policy-examples, changed
# only where the comment in this file says. SCPs never apply to the management
# account. Every SCP is attached to the Policy Staging OU first and tested in the
# policy test account; a second change attaches them to the real OUs.

locals {
  service_control_policies = {
    # Every action by a member account's root user, except in a short root session
    # from the management account (sts:AssumeRoot, centralized root access)
    deny_root_user = {
      name        = "DenyMemberRootUser"
      description = "Denies the member accounts' root users, except centralized root sessions"
      file        = "scp-deny-root-user.json"
    }
    # No IAM users or access keys; no IAM user passwords, password policy changes or
    # service-specific credentials, except in root sessions. The on-premises
    # cluster's scoped keys (users under the path /rl-onprem-cluster/ in
    # russetleaf-onprem, until step 9.1) are excepted by NotResource, with that
    # account's ID from the state, never from the repo.
    deny_iam_users = {
      name        = "DenyIAMUsers"
      description = "Denies IAM users, access keys and their sign-in credentials"
      file        = "scp-deny-iam-users.json.tftpl"
    }
    # Identity Center's SAML provider in each account cannot be changed or deleted
    protect_identity_center_saml = {
      name        = "ProtectIdentityCenterSAML"
      description = "Denies changing or deleting IAM Identity Center's SAML providers"
      file        = "scp-protect-identity-center-saml.json"
    }
    # CloudTrail, GuardDuty, Config, Security Hub and Access Analyzer: AWS's five
    # examples, CloudTrail's widened from one trail to all; the operator's admin and
    # break-glass sessions are the privileged roles the examples except, as they
    # set the services up (step 2.1b)
    protect_security_services = {
      name        = "ProtectSecurityServices"
      description = "Denies disabling or changing CloudTrail, GuardDuty, Config, Security Hub and Access Analyzer"
      file        = "scp-protect-security-services.json"
    }
    # Log Archive's buckets (step 2.1b spec, decision 1): no bypass of the trail
    # bucket's governance-mode retention, no deleted object versions, and no change to
    # the buckets' Object Lock, lifecycle, policy, versioning, encryption, Block Public
    # Access or access logging, nor their deletion, by anyone but Log Archive's apply
    # role, rl-logs-github-apply. The bucket names carry random suffixes from
    # envs/security, so they are matched by prefix. No role has that name until CI
    # plans and applies envs/security (improvement I1-29; bootstrap/github-roles.tf),
    # so until then a change to these buckets from the workstation means detaching
    # this SCP from the management account first.
    protect_log_archive_buckets = {
      name        = "ProtectLogArchiveBuckets"
      description = "Denies deleting log versions or changing Log Archive's buckets, except to its apply role"
      file        = "scp-protect-log-archive-buckets.json"
    }
    # us-east-1 and us-west-2 only; AWS's list of global services, less config:* and
    # kms:* (regional services here), plus chatbot:* (Amazon Q Developer in chat
    # applications "is a global service that requires access to all AWS Regions"; its
    # console calls us-east-2; step 2.1b), and no privileged-role exception; Regions
    # cannot be enabled or disabled
    restrict_regions = {
      name        = "RestrictRegions"
      description = "Denies requests outside us-east-1 and us-west-2, except to global services"
      file        = "scp-restrict-regions.json"
    }
    # RestrictRegions with one exception (Phase 2 step 1.2 spec, decision 1 A): the
    # deny no longer applies to a request whose bedrock:InferenceProfileArn is the
    # United States geographic profile us.anthropic.claude-haiku-5-5 in us-east-1, so
    # that profile can route to us-east-2 and us-west-2. Requests without the key, and
    # every other profile, are still denied outside the two Regions, and the
    # originating call stays limited to them (AWS, "Geographic cross-Region
    # inference": "This exemption can't bypass the Region restriction on the
    # originating call"). Only calls made in us-east-1 are exempt: a call made in
    # us-west-2 through the same United States profile carries a us-west-2 profile
    # ARN, so it is still denied when routed to us-east-2. The account in the ARN is a
    # wildcard, so no ID is in the repo. Kept on Policy Staging only, in place of RestrictRegions (rollout.tf),
    # until its test passes in russetleaf-policy-test. PENDING THE OPERATOR: how this
    # relaxing change reaches the real OUs (this policy swapped in per stage, or
    # RestrictRegions edited in one apply after the test) is the operator's decision
    # (step 1.2 spec, decision 10); nothing here moves it beyond Policy Staging.
    # PENDING THE OPERATOR (step 1.2 spec, decision 11): as built, the swap on Policy
    # Staging is option A, one apply that destroys the RestrictRegions attachment and
    # creates this one, so Policy Staging may briefly have no Region SCP; the
    # recommendation is C, two applies (attach beside, then detach). Not merged or
    # applied until decision 11 is answered; under B or C this change is rebuilt first.
    restrict_regions_bedrock_profile = {
      name        = "RestrictRegionsBedrockProfile"
      description = "RestrictRegions, except the us.anthropic.claude-haiku-5-5 inference profile from us-east-1"
      file        = "scp-restrict-regions-bedrock-profile.json"
    }
  }

  # Every SCP above and the one the console created
  all_scps = merge(
    { for key, policy in aws_organizations_policy.scp : key => policy.id },
    { deny_leave_and_close_account = aws_organizations_policy.deny_leave_and_close_account.id },
  )

  # SCPs kept off Policy Staging while a replacement is tried there in their place
  # (RestrictRegions, replaced by RestrictRegionsBedrockProfile; Phase 2 step 1.2)
  scps_replaced_on_policy_staging = ["restrict_regions"]

  # What the Policy Staging OU gets
  policy_staging_scps = {
    for key, id in local.all_scps : key => id if !contains(local.scps_replaced_on_policy_staging, key)
  }
}

resource "aws_organizations_policy" "scp" {
  for_each = local.service_control_policies

  name        = each.value.name
  description = each.value.description
  type        = "SERVICE_CONTROL_POLICY"
  # Minified: AWS limits an SCP to 10,240 characters, whitespace included. Files
  # without a placeholder render unchanged.
  content = jsonencode(jsondecode(templatefile("${path.module}/policies/${each.value.file}", {
    onprem_account_id = aws_organizations_account.this["russetleaf-onprem"].id
  })))
}

resource "aws_organizations_policy_attachment" "scp_policy_staging" {
  for_each = local.policy_staging_scps

  policy_id = each.value
  target_id = aws_organizations_organizational_unit.this["policy_staging"].id
}

# The Suspended OU: everything denied. Moving a compromised account here is the first
# containment step (ADR 1019); the OU is empty until then, so it is attached at once.
resource "aws_organizations_policy" "deny_all" {
  name        = "DenyAll"
  description = "Denies every action; for the Suspended OU"
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode(jsondecode(file("${path.module}/policies/scp-deny-all.json")))
}

resource "aws_organizations_policy_attachment" "deny_all_suspended" {
  policy_id = aws_organizations_policy.deny_all.id
  target_id = aws_organizations_organizational_unit.this["suspended"].id
}
