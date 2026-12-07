# IAM Identity Center: the instance was enabled in the console (an organization
# instance cannot be enabled otherwise), and the operator's user, the admin
# permission set and its assignment were made there too, then imported here.

data "aws_ssoadmin_instances" "this" {}

locals {
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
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

# Day-to-day administration; the read-only and break-glass sets follow
resource "aws_ssoadmin_permission_set" "admin" {
  name             = "admin"
  instance_arn     = local.instance_arn
  session_duration = "PT4H"
}

resource "aws_ssoadmin_managed_policy_attachment" "admin" {
  # checkov:skip=CKV_AWS_274:The admin and break-glass permission sets grant AdministratorAccess by design (step 2.0 spec, decisions of 2026-12-03); MFA is always required and sessions last 4 hours
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.admin.arn
  managed_policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_ssoadmin_account_assignment" "operator_admin_management" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.admin.arn
  principal_id       = aws_identitystore_user.operator.user_id
  principal_type     = "USER"
  target_id          = var.management_account_id
  target_type        = "AWS_ACCOUNT"
}
