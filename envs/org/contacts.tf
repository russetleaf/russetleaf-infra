# The Billing, Operations and Security alternate contacts on every account (Phase 1
# step 2.0 spec), so AWS's notices reach a person through each account's protected
# group address. The person, title and phone number are in org.tfvars.
#
# The management account sets its own contacts without an account ID: "The
# management account can't specify its own AccountId; it must call the operation in
# standalone context" (PutAlternateContact). It set them by hand in step 0.1 (AWS
# management account setup guide, Part 1, step 11), and they are imported below.
# Member accounts' contacts need trusted access for AWS Account Management
# (organization.tf): "you must first enable integration between AWS Account
# Management and Organizations".

locals {
  contact_types = toset(["BILLING", "OPERATIONS", "SECURITY"])

  member_contacts = {
    for pair in setproduct(keys(local.accounts), local.contact_types) :
    "${pair[0]}/${pair[1]}" => { account = pair[0], type = pair[1] }
  }
}

resource "aws_account_alternate_contact" "management" {
  for_each = local.contact_types

  alternate_contact_type = each.key
  name                   = var.alternate_contact.name
  title                  = var.alternate_contact.title
  email_address          = var.budget_alert_email
  phone_number           = var.alternate_contact.phone_number
}

resource "aws_account_alternate_contact" "member" {
  for_each = local.member_contacts

  account_id             = aws_organizations_account.this[each.value.account].id
  alternate_contact_type = each.value.type
  name                   = var.alternate_contact.name
  title                  = var.alternate_contact.title
  email_address          = var.account_emails[each.value.account]
  phone_number           = var.alternate_contact.phone_number

  depends_on = [aws_organizations_organization.this]
}

# The management account's contacts, set by hand in step 0.1; removed after the
# first apply that imports them.
import {
  for_each = local.contact_types
  to       = aws_account_alternate_contact.management[each.key]
  id       = each.key
}
