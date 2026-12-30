# The site's mail through Amazon SES: the domain identity for aws.russetleaf.dev with
# Easy DKIM (no private key of the project's own), with 2048-bit keys stated so that the
# key length is in code. Its three DKIM records are in this zone. Production access is
# requested once the identity shows Verified (Phase 3 step 1.2).

resource "aws_sesv2_email_identity" "this" {
  email_identity = var.domain_name

  dkim_signing_attributes {
    next_signing_key_length = "RSA_2048_BIT"
  }
}

# "selector1._domainkey.yourdomain.com CNAME selector1.<SigningHostedZone>"; the
# signing zone was read as dkim.amazonses.com for us-east-1 in envs/onprem
resource "aws_route53_record" "ses_dkim" {
  count = 3

  zone_id = aws_route53_zone.this.zone_id
  name    = "${aws_sesv2_email_identity.this.dkim_signing_attributes[0].tokens[count.index]}._domainkey.${var.domain_name}"
  type    = "CNAME"
  ttl     = 1800
  records = ["${aws_sesv2_email_identity.this.dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}
