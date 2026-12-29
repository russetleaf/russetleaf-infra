# The edge web ACL and the edge itself (Phase 3 step 1.2; ADRs 3009 and 3010).
# modules/cloudfront-edge builds, in the spec's order of dependencies: the zone and its
# delegation at Cloudflare, the certificates, the distribution and its Free plan
# subscription, the origin secret, SES with DKIM, the RDS and DNSSEC keys, and DNSSEC
# signing with the DS record last.

locals {
  # SizeRestrictions_BODY counts instead of blocking, so media uploads and long post
  # saves in /wp-admin pass the edge: spec 1.2 decision 3, decided A on 2026-12-29
  # (russetleaf-docs #558), an accepted deviation in the statement of applicability
  # (control 8.21)
  edge_managed_rule_count_overrides = {
    core_rule_set = ["SizeRestrictions_BODY"]
  }

  # rl_aws_ksk: spec 1.2 decision 2, decided A on 2026-12-29 (russetleaf-docs #551)
  edge_ksk_name = "rl_aws_ksk"
}

# The five rules the Free plan allows (ADR 3009): the core rule set, known bad inputs,
# the Amazon IP reputation list, the rate-based rule on /wp-login.php and the block of
# /xmlrpc.php, the module's defaults. The web ACL cannot be removed while the plan is
# active, so it is changed only in place (spec 1.2, Risks and rollback)
module "edge_web_acl" {
  source = "../../modules/waf-web-acl"

  name        = "rl-aws-edge"
  scope       = "CLOUDFRONT"
  description = "aws.russetleaf.dev at CloudFront (russetleaf-infra envs/aws-edge)"
  max_rules   = 5

  managed_rule_count_overrides = local.edge_managed_rule_count_overrides
}

module "edge" {
  source = "../../modules/cloudfront-edge"

  cloudflare_zone_id     = var.cloudflare_zone_id
  web_acl_arn            = module.edge_web_acl.arn
  media_bucket           = local.cloudfront_buckets.media
  offline_bucket         = local.cloudfront_buckets.offline
  key_administrator_arns = var.key_administrator_arns
  ksk_name               = local.edge_ksk_name
}
