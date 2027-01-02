# IAM Identity Center: the instance was enabled in the console (an organization
# instance cannot be enabled otherwise), and the operator's user, the admin
# permission set and its assignment were made there too, then imported here.

data "aws_ssoadmin_instances" "this" {}

locals {
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)

  # The step 2.0 spec's permission sets, each assigned to the operator on every
  # account; MFA is required at every sign-in (setup guide, Part 2)
  permission_sets = {
    "admin" = {
      description      = "Day-to-day administration"
      managed_policy   = "arn:aws:iam::aws:policy/AdministratorAccess"
      session_duration = "PT4H"
    }
    "break-glass" = {
      description      = "Only when admin cannot be used; every use is alerted"
      managed_policy   = "arn:aws:iam::aws:policy/AdministratorAccess"
      session_duration = "PT1H"
    }
    "read-only" = {
      description      = "Reading configuration and data, changing nothing"
      managed_policy   = "arn:aws:iam::aws:policy/ReadOnlyAccess"
      session_duration = "PT4H"
    }
  }

  # The console page every permission set opens: Identity Center does not keep the
  # last Region between sign-ins ("The last-visited Region doesn't persist across
  # IAM Identity Center sessions"), and a relay state URL with the Region in it starts
  # every session in us-east-1, where the project's Region-bound services run
  relay_state = "https://us-east-1.console.aws.amazon.com/console/home?region=us-east-1"

  assignments = {
    for pair in setproduct(keys(local.permission_sets), keys(local.account_ids)) :
    "${pair[0]}/${pair[1]}" => { permission_set = pair[0], account = pair[1] }
  }
}

resource "aws_identitystore_user" "operator" {
  identity_store_id = local.identity_store_id
  user_name         = var.operator.user_name
  display_name      = var.operator.display_name

  name {
    given_name  = var.operator.given_name
    family_name = var.operator.family_name
  }

  emails {
    value   = var.operator.user_name
    type    = "work"
    primary = true
  }
}

resource "aws_ssoadmin_permission_set" "this" {
  for_each = local.permission_sets

  name             = each.key
  description      = each.value.description
  instance_arn     = local.instance_arn
  session_duration = each.value.session_duration
  relay_state      = local.relay_state
}

# Every permission set in the instance, including any made outside this code (in the
# console, or by another tool), must open the console in us-east-1: every plan warns
# about one that does not. Permission sets made here get the relay state above.
data "aws_ssoadmin_permission_sets" "all" {
  instance_arn = local.instance_arn
}

data "aws_ssoadmin_permission_set" "all" {
  for_each = toset(data.aws_ssoadmin_permission_sets.all.arns)

  instance_arn = local.instance_arn
  arn          = each.value
}

check "permission_sets_open_us_east_1" {
  assert {
    condition = alltrue([
      for ps in data.aws_ssoadmin_permission_set.all : ps.relay_state == local.relay_state
    ])
    error_message = "These permission sets do not open the console in us-east-1: ${join(", ", [for ps in data.aws_ssoadmin_permission_set.all : ps.name if ps.relay_state != local.relay_state])}. Add them to local.permission_sets, or set their relay state to local.relay_state."
  }
}

resource "aws_ssoadmin_managed_policy_attachment" "this" {
  # checkov:skip=CKV_AWS_274:PENDING the operator (step 2.0 spec, decision 1 on AdministratorAccess) for admin's AdministratorAccess, whose requirement no record states. Requirement for break-glass: it needs AdministratorAccess to repair a broken admin permission set; used only for the admin and break-glass permission sets (step 2.0 spec, decisions of 2026-12-03), break-glass only when admin cannot be used; limited by MFA on every sign-in, sessions of 4 hours (admin) and 1 hour (break-glass), and an alert on each break-glass sign-in (step 2.1b spec, decision 8)
  for_each = local.permission_sets

  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.key].arn
  managed_policy_arn = each.value.managed_policy
}

resource "aws_ssoadmin_account_assignment" "operator" {
  for_each = local.assignments

  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn
  principal_id       = aws_identitystore_user.operator.user_id
  principal_type     = "USER"
  target_id          = local.account_ids[each.value.account]
  target_type        = "AWS_ACCOUNT"

  # A permission set's policy is attached before it is assigned
  depends_on = [aws_ssoadmin_managed_policy_attachment.this]
}

# The imported admin resources, renamed when the permission sets became a map
moved {
  from = aws_ssoadmin_permission_set.admin
  to   = aws_ssoadmin_permission_set.this["admin"]
}

moved {
  from = aws_ssoadmin_managed_policy_attachment.admin
  to   = aws_ssoadmin_managed_policy_attachment.this["admin"]
}

moved {
  from = aws_ssoadmin_account_assignment.operator_admin_management
  to   = aws_ssoadmin_account_assignment.operator["admin/russetleaf-management"]
}
