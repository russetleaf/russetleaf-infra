# ACM certificates, validated through DNS in the zone: the site's for CloudFront, which
# must be in us-east-1, and the origin's for the ALB, in the ALB's Region (Phase 3
# step 1.2). Validation waits for the delegation at Cloudflare to resolve.

locals {
  certificates = {
    cloudfront = { domain = var.domain_name, region = "us-east-1" }
    origin     = { domain = var.origin_domain_name, region = var.origin_certificate_region }
  }
}

resource "aws_acm_certificate" "this" {
  for_each = local.certificates

  region            = each.value.region
  domain_name       = each.value.domain
  validation_method = "DNS"

  options {
    certificate_transparency_logging_preference = "ENABLED"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# One record per certificate, each of which has one name; keyed by the certificate, so
# for_each is known at plan
resource "aws_route53_record" "certificate_validation" {
  for_each = local.certificates

  zone_id         = aws_route53_zone.this.zone_id
  name            = one(aws_acm_certificate.this[each.key].domain_validation_options).resource_record_name
  type            = one(aws_acm_certificate.this[each.key].domain_validation_options).resource_record_type
  records         = [one(aws_acm_certificate.this[each.key].domain_validation_options).resource_record_value]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  for_each = local.certificates

  region                  = each.value.region
  certificate_arn         = aws_acm_certificate.this[each.key].arn
  validation_record_fqdns = [aws_route53_record.certificate_validation[each.key].fqdn]

  depends_on = [cloudflare_dns_record.delegation]
}
