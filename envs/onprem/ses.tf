# The site's mail through Amazon SES (Phase 1 step 2.3 spec, "SES"; decision 7): the
# domain identity russetleaf.dev in us-east-1 with Easy DKIM, which OpenTofu gets by
# leaving out dkim_signing_attributes. DMARC passes through DKIM, so the domain's SPF
# record is unchanged: "in SES, SPF is implicitly set up for you". Production access is
# requested once the identity shows Verified (README, "SES").

resource "aws_sesv2_email_identity" "russetleaf" {
  email_identity = "russetleaf.dev"
}

# The three Easy DKIM records: "selector1._domainkey.yourdomain.com CNAME
# selector1.<SigningHostedZone>". The provider does not expose SigningHostedZone, so it
# was read once with aws sesv2 get-email-identity (2026-12-23) rather than assumed. DNS
# only, since Cloudflare's proxy serves only HTTP.
locals {
  ses_dkim_signing_zone = "dkim.amazonses.com"
}

resource "cloudflare_dns_record" "ses_dkim" {
  count = 3

  zone_id = var.cloudflare_zone_id
  name    = "${aws_sesv2_email_identity.russetleaf.dkim_signing_attributes[0].tokens[count.index]}._domainkey.russetleaf.dev"
  type    = "CNAME"
  content = "${aws_sesv2_email_identity.russetleaf.dkim_signing_attributes[0].tokens[count.index]}.${local.ses_dkim_signing_zone}"
  proxied = false
  ttl     = 1
  comment = "SES Easy DKIM (russetleaf-infra envs/onprem)"
}
