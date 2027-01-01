# The media distribution for media.russetleaf.dev (Phase 1 step 5.2 spec, decision 1A):
# CloudFront with origin access control reads the private media bucket's uploads/
# prefix, on the flat-rate Free plan, behind an AWS WAF web ACL, with an ACM
# certificate and a DNS-only record in Cloudflare. S3-Uploads writes keys under uploads/
# and builds URLs from S3_UPLOADS_BUCKET_URL (https://media.russetleaf.dev); every key
# outside uploads/ answers 403 through the distribution. Personal-data exports sit at
# the bucket's root, wp-personal-data-exports/, outside uploads/*, where the image's
# privacy-exports must-use plugin writes them (decision 8A, 2026-12-29), so the
# distribution cannot read or cache them. Everything is in us-east-1.

# The Free plan requires a web ACL in the CLOUDFRONT scope and allows 5 rules and no
# WAF logs (CloudWatch metrics on every rule: WAF.10, WAF.12). The media hostname serves
# only images from S3, so the WordPress rules (the login rate limit and the xmlrpc
# block) are off. Pending the operator (step 5.2 spec, decisions proposed in
# russetleaf-docs pull request 527, pending): the rule set (decision 14, built as
# option A), the name rl-onprem-media (decision 17) and the lower-case metric names
# rl-onprem-media-<rule> (decision 18).
module "media_web_acl" {
  source = "../../modules/waf-web-acl"

  name        = "rl-onprem-media"
  scope       = "CLOUDFRONT"
  description = "media.russetleaf.dev on CloudFront's Free plan (step 5.2)"
  max_rules   = 5

  rules = {
    ip_reputation    = true
    known_bad_inputs = true
    core_rule_set    = true
    login_rate_limit = false
    block_xmlrpc     = false
  }
}

module "media_distribution" {
  source = "../../modules/cloudfront-media"

  name               = "rl-onprem-media"
  domain_name        = "media.russetleaf.dev"
  cloudflare_zone_id = var.cloudflare_zone_id
  read_prefix        = "uploads"
  web_acl_arn        = module.media_web_acl.arn

  bucket = {
    name                 = module.media.name
    arn                  = module.media.arn
    regional_domain_name = module.media.regional_domain_name
  }
}
