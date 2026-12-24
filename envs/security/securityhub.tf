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

# S3.9 suppressed for two buckets (decision 12): the access-log bucket, which AWS says
# to suppress ("The target logging bucket does not need to have server access logging
# enabled, and you should suppress findings for this bucket"), and the state bucket,
# whose access logs could go only to a bucket in its own account and whose object
# reads and writes the trail records as data events. A rule applies only in its own
# Region; all the buckets are in us-east-1. It acts on findings created or updated
# after it exists, within 12-24 hours.
resource "aws_securityhub_automation_rule" "s3_9_log_buckets" {
  provider = aws.security

  rule_name   = "rl-org-suppress-s3-9-log-buckets"
  description = "S3.9 is suppressed for the access-log buckets, the OpenTofu state bucket and the Loki and Tempo buckets (step 2.1b, decision 12; step 2.3, decision 4)"
  rule_order  = 1
  rule_status = "ENABLED"

  criteria {
    compliance_security_control_id {
      comparison = "EQUALS"
      value      = "S3.9"
    }
    resource_id {
      comparison = "EQUALS"
      value      = local.access_log_bucket_arn
    }
    resource_id {
      comparison = "EQUALS"
      value      = "arn:aws:s3:::${local.state_bucket_name}"
    }
    # russetleaf-onprem (step 2.3, decision 4): its access-log bucket, and Loki's and
    # Tempo's, which only their scoped keys touch and GuardDuty's S3 Protection watches
    dynamic "resource_id" {
      for_each = ["s3-access-logs", "logs", "traces"]
      content {
        comparison = "EQUALS"
        value      = "arn:aws:s3:::rl-onprem-${resource_id.value}-${local.onprem_bucket_suffix}"
      }
    }
  }

  actions {
    type = "FINDING_FIELDS_UPDATE"
    finding_fields_update {
      note {
        text       = "Suppressed by decision 12 of the step 2.1b spec and decision 4 of the step 2.3 spec: a log bucket, a bucket whose object access the organization trail records, or a bucket only its scoped key uses."
        updated_by = "envs/security"
      }
      workflow {
        status = "SUPPRESSED"
      }
    }
  }
}

# IAM.28 suppressed for the six accounts other than Security Tooling, in both Regions
# (the operator's choice, 2026-12-23): the organization analyzer in Security Tooling
# covers every account's resources, but IAM.28 counts only an analyzer in the account
# itself; the control keeps running, and passing, in Security Tooling. Security Hub
# CSPM's policy turns controls off for every account at once, so the suppression scopes
# it, and "An automation rule applies only in the AWS Region in which it's created".
resource "aws_securityhub_automation_rule" "iam_28_member_accounts" {
  for_each = local.regions
  provider = aws.security

  region      = each.key
  rule_name   = "rl-org-suppress-iam-28-member-accounts"
  description = "IAM.28 is suppressed outside Security Tooling, whose organization analyzer covers every account (step 2.1b follow-up)"
  rule_order  = 2
  rule_status = "ENABLED"

  criteria {
    compliance_security_control_id {
      comparison = "EQUALS"
      value      = "IAM.28"
    }

    dynamic "aws_account_id" {
      for_each = [for code in ["mgmt", "logs", "shared", "onprem", "backup", "policytest"] : var.account_ids[code]]
      content {
        comparison = "EQUALS"
        value      = aws_account_id.value
      }
    }
  }

  actions {
    type = "FINDING_FIELDS_UPDATE"
    finding_fields_update {
      note {
        text       = "Suppressed: the organization's external-access analyzer in Security Tooling covers this account (step 2.1b)."
        updated_by = "envs/security"
      }
      workflow {
        status = "SUPPRESSED"
      }
    }
  }
}
