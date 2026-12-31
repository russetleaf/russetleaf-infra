# The database and the cache of aws.russetleaf.dev (Phase 3 plan step 1.6; ADR 3007),
# created and destroyed with the demo stack, with the operator's answers to the step
# 1.6 spec's decisions (2026-12-29):
#
# - Decision 1 (A): the site scope, rl-aws-wordpress and rl-aws-valkey, and final
#   snapshots rl-aws-wordpress-final-<yyyymmddthhmmssz>: the modules' defaults.
# - Decision 2 (A): the spike (spikes/rds-iam) decides how the proxy logs in to the
#   database: var.rds_proxy_auth_scheme, IAM_AUTH if it passes, SECRETS if it fails.
# - Decision 3 (A): GuardDuty RDS Protection's login monitoring is on, set
#   organization-wide in envs/security; the module then refuses an engine before
#   11.4.10.
# - Decision 4 (A): the old final snapshots are deleted by a last step of demo-down
#   (step 5.1), so nothing here.
# - Decision 6 (B): Valkey at rest under the RDS key alias/rl-aws-rds.
# - Decision 7 (B): every secret under alias/rl-aws-secrets.
# - Decision 8 (B): the db-setup Job reaches the instance straight, from the same
#   security group as the proxy's clients (the module's rule).
#
# The content is kept between demos in a final snapshot that the next apply restores
# (the module's restore logic).

locals {
  # The latest MariaDB 11.4 release on RDS when this was written (AWS What's New,
  # 2026-09: "community MariaDB minor versions 10.6.28, 10.11.19, 11.4.13, ...").
  # auto_minor_version_upgrade keeps later 11.4 releases coming; confirm before the
  # first apply with aws rds describe-db-engine-versions --engine mariadb
  mariadb_engine_version = "11.4.13"

  # The latest Valkey on ElastiCache's node-based clusters (ElastiCache's "Engine
  # versions and upgrading" page: "ElastiCache version 9.2 for Valkey is available on
  # node-based clusters"); confirm with aws elasticache describe-cache-engine-versions
  # --engine valkey
  valkey_engine_version = "9.2"

  # Decision 3 (A), applied in envs/security (rds_login_events enabled)
  guardduty_rds_login_monitoring = true

  # The security groups that reach the proxy and the instance on 3306 and Valkey on
  # 6379: the EKS cluster security group, which the pods' network interfaces use with
  # the VPC CNI. The cluster is not yet in this root (step 1.4 builds
  # modules/eks-cluster); the change that wires it sets this to
  # [module.eks_cluster.cluster_security_group_id]. Until then nothing reaches the
  # database or the cache, which fails closed
  database_client_security_group_ids = []
}

# RDS Proxy uses every private subnet, and "US East (N. Virginia) Region does not
# support RDS Proxy in the use1-az3 Availability Zone" (Amazon RDS Proxy, Quotas and
# limitations). Zone names map to zone IDs differently in each account, so the plan
# stops here, before any resource is created, if one of the network's zones is
# use1-az3 in russetleaf-aws
data "aws_availability_zone" "private" {
  for_each = toset(local.availability_zones)

  name = each.key

  lifecycle {
    postcondition {
      condition     = self.zone_id != "use1-az3"
      error_message = "${each.key} is use1-az3 in this account, where RDS Proxy does not run: choose another zone in local.availability_zones (network.tf)."
    }
  }
}

module "database" {
  source = "../../modules/rds-mariadb"

  proxy_auth_scheme              = var.rds_proxy_auth_scheme
  guardduty_rds_login_monitoring = local.guardduty_rds_login_monitoring
  engine_version                 = local.mariadb_engine_version

  kms_key_arn         = local.rds_kms_key_arn
  secrets_kms_key_arn = local.secrets_kms_key_arn

  vpc_id                    = module.network.vpc_id
  private_subnet_ids        = module.network.private_subnet_ids
  client_security_group_ids = local.database_client_security_group_ids

  # Used only under SECRETS. The endpoint group already admits 443 from the whole VPC
  # (modules/vpc-network), the proxy's network interfaces included, so no rule from
  # the proxy's group is added to it
  secrets_manager_endpoint_security_group_id = module.network.endpoint_security_group_id

  # Under SECRETS, the rotation function is improvement I1-176, built only if the
  # spike fails (decision 2, A); none until then
  wordpress_secret_rotation_lambda_arn = null
}

module "cache" {
  source = "../../modules/elasticache-valkey"

  engine_version = local.valkey_engine_version

  kms_key_arn         = local.rds_kms_key_arn
  secrets_kms_key_arn = local.secrets_kms_key_arn

  vpc_id                    = module.network.vpc_id
  private_subnet_ids        = module.network.private_subnet_ids
  client_security_group_ids = local.database_client_security_group_ids
}
