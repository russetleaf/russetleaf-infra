# The records made by hand before OpenTofu managed the zone, adopted with import
# blocks so the plan shows no change to them (Phase 1 step 2.3). IDs from the API,
# 2026-12-23. TXT contents keep the quotes Cloudflare stores.

# The docs site on GitHub Pages (ADR 1038); DNS only
import {
  to = cloudflare_dns_record.docs
  id = "${var.cloudflare_zone_id}/ba24f0ae89dea5f4e32108eb04f6a21d"
}

resource "cloudflare_dns_record" "docs" {
  zone_id = var.cloudflare_zone_id
  name    = "docs.russetleaf.dev"
  type    = "CNAME"
  content = "russetleaf.github.io"
  proxied = false
  ttl     = 1
}

# Google Workspace's mail (ADR 1059)
import {
  to = cloudflare_dns_record.mx
  id = "${var.cloudflare_zone_id}/e4e466120f93575e738a4b9afdb4c2ff"
}

resource "cloudflare_dns_record" "mx" {
  zone_id  = var.cloudflare_zone_id
  name     = "russetleaf.dev"
  type     = "MX"
  content  = "smtp.google.com"
  priority = 10
  proxied  = false
  ttl      = 300
}

# DMARC, p=none until improvement I1-5
import {
  to = cloudflare_dns_record.dmarc
  id = "${var.cloudflare_zone_id}/00e64b210284d920d543a0bbf0406600"
}

resource "cloudflare_dns_record" "dmarc" {
  zone_id = var.cloudflare_zone_id
  name    = "_dmarc.russetleaf.dev"
  type    = "TXT"
  content = "\"v=DMARC1; p=none; rua=mailto:dmarc-reports@russetleaf.dev\""
  proxied = false
  ttl     = 1
}

# GitHub's verification of the organization's domain (ADR 1060)
import {
  to = cloudflare_dns_record.github_org
  id = "${var.cloudflare_zone_id}/5195523aee2456e723d13b2944d212bf"
}

resource "cloudflare_dns_record" "github_org" {
  zone_id = var.cloudflare_zone_id
  name    = "_gh-russetleaf-o.russetleaf.dev"
  type    = "TXT"
  content = "\"a91fe87efe\""
  proxied = false
  ttl     = 1
}

# GitHub Pages' verification of the domain
import {
  to = cloudflare_dns_record.github_pages
  id = "${var.cloudflare_zone_id}/a06daa01c74d91469952c984a9db71fc"
}

resource "cloudflare_dns_record" "github_pages" {
  zone_id = var.cloudflare_zone_id
  name    = "_github-pages-challenge-russetleaf.russetleaf.dev"
  type    = "TXT"
  content = "\"c466650af490fe0ada300dc85f236f\""
  proxied = false
  ttl     = 1
}

# Google Workspace's DKIM key
import {
  to = cloudflare_dns_record.google_dkim
  id = "${var.cloudflare_zone_id}/9ad154e9248a00b28fb54daac0f7d835"
}

resource "cloudflare_dns_record" "google_dkim" {
  zone_id = var.cloudflare_zone_id
  name    = "google._domainkey.russetleaf.dev"
  type    = "TXT"
  content = "\"v=DKIM1;k=rsa;p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAvMqzTcYYOhOQdbimhA6Of7Waee8Oqes9RP7dlgl7PztsgrFnqCfJmuwV2IjNwtmgKsHjH1jvXDXNM5gZJ6em16fu+kNW1KuXoXB5shS6qLBLfA9EUAUAWBVBwu2Oi1TvIzIR5ok4iYqEUIrN9HNWImAuHMWvDr6f7cvA2O/tp3BV1osu1jtPqbp8trOFU5qpS7u\" \"rfIvjuS8jXuJ5ggRvKTZHXjDNkrUZg+/OKK6arAq3jXgdtNfEUZHA5138+EnHLXKtUmdHn0Na8PzZHNZxq9Il2elFwziTnMlwaI867LLzrq8SAOd0sK3S3qODc7ka3qlQZd3/O/gByYPAetLo7QIDAQAB\""
  proxied = false
  ttl     = 3600
}

# SPF for Google Workspace; SES needs none (decision 7)
import {
  to = cloudflare_dns_record.spf
  id = "${var.cloudflare_zone_id}/f0aef0b1c805d8dc9e499dbc20e5aa38"
}

resource "cloudflare_dns_record" "spf" {
  zone_id = var.cloudflare_zone_id
  name    = "russetleaf.dev"
  type    = "TXT"
  content = "\"v=spf1 include:_spf.google.com ~all\""
  proxied = false
  ttl     = 3600
}

# Google Workspace's domain verification
import {
  to = cloudflare_dns_record.google_site
  id = "${var.cloudflare_zone_id}/5a3db33a31e1d83c0eb63061711875e6"
}

resource "cloudflare_dns_record" "google_site" {
  zone_id = var.cloudflare_zone_id
  name    = "russetleaf.dev"
  type    = "TXT"
  content = "\"google-site-verification=T9zyONwdwW6iTklSgPwHTYeZjo_mypZVYkywt3fDN7c\""
  proxied = false
  ttl     = 3600
}
