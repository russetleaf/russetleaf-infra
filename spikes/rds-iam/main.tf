# The spike's database: the demo stack's module (modules/rds-mariadb), so the spike
# tests the code the demo stack runs, with the settings approach 1 sets: a single-AZ
# instance on the smallest class, end-to-end IAM through the proxy (decision 2, A),
# no restore, and names that end -test (naming standard: a resource created for a
# test and deleted in the same procedure), so the final snapshot that tofu destroy
# takes, rl-aws-wordpress-test-final-<time>, never matches the demo stack's restore
# pattern. The README's destroy path deletes it.

locals {
  instance_class    = "db.t4g.micro"
  multi_az          = false
  proxy_auth_scheme = "IAM_AUTH"
  # The demo stack's engine (envs/aws, database.tf): GuardDuty RDS Protection's
  # login monitoring is on organization-wide (decision 3, A), which needs 11.4.10 or
  # later
  engine_version = "11.4.13"
}

# "US East (N. Virginia) Region does not support RDS Proxy in the use1-az3
# Availability Zone" (Amazon RDS Proxy, Quotas and limitations); zone names map to
# zone IDs differently in each account, so the IDs are checked
data "aws_subnet" "private" {
  for_each = toset(var.private_subnet_ids)

  id = each.key

  lifecycle {
    postcondition {
      condition     = self.availability_zone_id != "use1-az3" && self.vpc_id == var.vpc_id
      error_message = "${each.key} must be in var.vpc_id and outside use1-az3, where RDS Proxy does not run."
    }
  }
}

module "db" {
  # checkov:skip=CKV_AWS_157:Requirement: the spike tests IAM authentication through the proxy for about an hour, which needs no second zone (step 1.6 spec, approach 1); used only for the spike's instance rl-aws-wordpress-test, never the demo stack's, which is Multi-AZ; limited by no data (no restore, restore_from_final_snapshot = false), its destruction in the same sitting with its final snapshot deleted by the README's destroy path, encryption at rest under var.rds_kms_key_arn, no public access in the private subnets, and connections from the cluster security group only
  source = "../../modules/rds-mariadb"

  name                  = "rl-aws-wordpress-test"
  final_snapshot_prefix = "rl-aws-wordpress-test-final"

  proxy_auth_scheme              = local.proxy_auth_scheme
  guardduty_rds_login_monitoring = true
  engine_version                 = local.engine_version
  instance_class                 = local.instance_class
  multi_az                       = local.multi_az
  restore_from_final_snapshot    = false

  kms_key_arn         = var.rds_kms_key_arn
  secrets_kms_key_arn = var.secrets_kms_key_arn

  vpc_id             = var.vpc_id
  private_subnet_ids = var.private_subnet_ids
  # The pods reach the proxy, and the setup pod the instance (decision 8, B), from
  # the cluster security group
  client_security_group_ids = [var.cluster_security_group_id]

  depends_on = [data.aws_subnet.private]
}

# The instance's address, which the setup pod connects to straight (decision 8, B);
# read once the instance exists
data "aws_db_instance" "this" {
  db_instance_identifier = module.db.instance_identifier

  depends_on = [module.db]
}
