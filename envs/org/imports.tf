# One-time imports of what Part 2 of the AWS management account setup guide made in
# the console. The IDs are looked up, so none is written here; this file is deleted
# once the import has been applied.

data "aws_organizations_organization" "this" {}

data "aws_ssoadmin_permission_set" "admin" {
  instance_arn = local.instance_arn
  name         = "admin"
}

data "aws_identitystore_user" "operator" {
  identity_store_id = local.identity_store_id

  alternate_identifier {
    unique_attribute {
      attribute_path  = "UserName"
      attribute_value = var.operator.user_name
    }
  }
}

data "aws_organizations_policies" "scps" {
  filter = "SERVICE_CONTROL_POLICY"
}

data "aws_organizations_policy" "scp" {
  for_each  = toset(data.aws_organizations_policies.scps.ids)
  policy_id = each.value
}

locals {
  deny_leave_policy_id = one([for id, p in data.aws_organizations_policy.scp : id if p.name == "DenyLeaveAndCloseAccount"])
}

import {
  to = aws_organizations_organization.this
  id = data.aws_organizations_organization.this.id
}

import {
  to = aws_organizations_policy.deny_leave_and_close_account
  id = local.deny_leave_policy_id
}

import {
  to = aws_identitystore_user.operator
  id = "${local.identity_store_id}/${data.aws_identitystore_user.operator.user_id}"
}

import {
  to = aws_ssoadmin_permission_set.admin
  id = "${data.aws_ssoadmin_permission_set.admin.arn},${local.instance_arn}"
}

import {
  to = aws_ssoadmin_managed_policy_attachment.admin
  id = "arn:aws:iam::aws:policy/AdministratorAccess,${data.aws_ssoadmin_permission_set.admin.arn},${local.instance_arn}"
}

import {
  to = aws_ssoadmin_account_assignment.operator_admin_management
  id = "${data.aws_identitystore_user.operator.user_id},USER,${var.management_account_id},AWS_ACCOUNT,${data.aws_ssoadmin_permission_set.admin.arn},${local.instance_arn}"
}
