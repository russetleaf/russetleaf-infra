# The member accounts (Phase 1 step 2.0 spec). Each root email is a Google group
# named by its address (Google Workspace setup guide, Part 4); the addresses are in
# org.tfvars and the Bitwarden note "AWS Organization russetleaf - account root emails". The accounts are
# created after centralized root access is enabled, so they have no root credentials.
#
# An account cannot simply be deleted: a closed account stays in the Organization,
# counting toward its account quota, for the 90-day post-closure period. prevent_destroy stops a plan from closing or removing one.

locals {
  # The first batch (decision log, 2026-12-18): the Organization's account quota is
  # still 5, so russetleaf-backup ("infrastructure") and russetleaf-policy-test
  # ("policy_staging") join this map when AWS raises it, and the map is then the
  # same six accounts a build from scratch creates (step 2.0 spec, "Accounts in two
  # batches").
  accounts = {
    "russetleaf-shared-services"  = "infrastructure"
    "russetleaf-log-archive"      = "security"
    "russetleaf-onprem"           = "workloads"
    "russetleaf-security-tooling" = "security"
  }

  # Every account the operator is assigned to, the management account included
  account_ids = merge(
    { "russetleaf-management" = var.management_account_id },
    { for name, account in aws_organizations_account.this : name => account.id },
  )
}

resource "aws_organizations_account" "this" {
  for_each = local.accounts

  name              = each.key
  email             = var.account_emails[each.key]
  parent_id         = aws_organizations_organizational_unit.this[each.value].id
  close_on_deletion = false

  depends_on = [aws_iam_organizations_features.root_access]

  lifecycle {
    prevent_destroy = true
    # Set only at creation; AWS does not return them afterwards
    ignore_changes = [role_name, iam_user_access_to_billing]
  }
}
