# Account-level settings no Organization policy covers (Phase 1 step 2.1b spec), in
# every account: EBS encryption by default, "a Region-specific setting", and the
# Systems Manager settings of SSM.6 and SSM.7 (decision 12), in both Regions; and the
# support role of IAM.18. S3 Block Public Access is set by the S3 Organization policy
# in envs/org.

locals {
  # SSM.7: "The block public sharing setting is an account level setting that can
  # differ for each AWS Region". SSM.6: Automation's script output to CloudWatch Logs,
  # in the log group Automation creates if it does not exist
  ssm_settings = {
    public_sharing  = { id = "/ssm/documents/console/public-sharing-permission", value = "Disable" }
    log_destination = { id = "/ssm/automation/customer-script-log-destination", value = "CloudWatch" }
    log_group       = { id = "/ssm/automation/customer-script-log-group-name", value = "/aws/ssm/automation/executeScript" }
  }
  ssm_settings_by_region = {
    for pair in setproduct(local.regions, keys(local.ssm_settings)) :
    "${pair[0]}/${pair[1]}" => merge(local.ssm_settings[pair[1]], { region = pair[0] })
  }
}

resource "aws_ebs_encryption_by_default" "mgmt" {
  for_each = local.regions
  provider = aws.mgmt

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "security" {
  for_each = local.regions
  provider = aws.security

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "logs" {
  for_each = local.regions
  provider = aws.logs

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "shared" {
  for_each = local.regions
  provider = aws.shared

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "onprem" {
  for_each = local.regions
  provider = aws.onprem

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "backup" {
  for_each = local.regions
  provider = aws.backup

  region  = each.key
  enabled = true
}

resource "aws_ebs_encryption_by_default" "policytest" {
  for_each = local.regions
  provider = aws.policytest

  region  = each.key
  enabled = true
}

resource "aws_ssm_service_setting" "mgmt" {
  for_each = local.ssm_settings_by_region
  provider = aws.mgmt

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_mgmt" {
  source    = "./modules/support-role"
  providers = { aws = aws.mgmt }

  account_code = "mgmt"
}

resource "aws_ssm_service_setting" "security" {
  for_each = local.ssm_settings_by_region
  provider = aws.security

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_security" {
  source    = "./modules/support-role"
  providers = { aws = aws.security }

  account_code = "security"
}

resource "aws_ssm_service_setting" "logs" {
  for_each = local.ssm_settings_by_region
  provider = aws.logs

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_logs" {
  source    = "./modules/support-role"
  providers = { aws = aws.logs }

  account_code = "logs"
}

resource "aws_ssm_service_setting" "shared" {
  for_each = local.ssm_settings_by_region
  provider = aws.shared

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_shared" {
  source    = "./modules/support-role"
  providers = { aws = aws.shared }

  account_code = "shared"
}

resource "aws_ssm_service_setting" "onprem" {
  for_each = local.ssm_settings_by_region
  provider = aws.onprem

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_onprem" {
  source    = "./modules/support-role"
  providers = { aws = aws.onprem }

  account_code = "onprem"
}

resource "aws_ssm_service_setting" "backup" {
  for_each = local.ssm_settings_by_region
  provider = aws.backup

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_backup" {
  source    = "./modules/support-role"
  providers = { aws = aws.backup }

  account_code = "backup"
}

resource "aws_ssm_service_setting" "policytest" {
  for_each = local.ssm_settings_by_region
  provider = aws.policytest

  region        = each.value.region
  setting_id    = each.value.id
  setting_value = each.value.value
}

module "support_role_policytest" {
  source    = "./modules/support-role"
  providers = { aws = aws.policytest }

  account_code = "policytest"
}

# russetleaf-policy-test keeps its own account-level S3 Block Public Access, all four
# settings on, instead of the S3 Organization policy (spec, decision 9): step 2.0's
# RCP test turns it off for a moment, which "PutPublicAccessBlock ... will return an
# Access Denied error" forbids while the policy applies
resource "aws_s3_account_public_access_block" "policytest" {
  provider = aws.policytest

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
