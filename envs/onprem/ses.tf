# The site's mail through Amazon SES (Phase 1 step 2.3 spec, "SES"; decision 7): the
# domain identity russetleaf.dev in us-east-1 with Easy DKIM, which OpenTofu gets by
# leaving out dkim_signing_attributes. DMARC passes through DKIM, so the domain's SPF
# record is unchanged: "in SES, SPF is implicitly set up for you". Production access is
# requested once the identity shows Verified (README, "SES").

resource "aws_sesv2_email_identity" "russetleaf" {
  email_identity = "russetleaf.dev"
}
