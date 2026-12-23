# russetleaf.dev's settings, WAF and response headers at Cloudflare (Phase 1 step 2.3
# spec, "Cloudflare"; decision 8), on the Free plan, whose limits the verifier quoted:
# one rate-limiting rule ("Path" only, "IP" counting, "10 s" period and timeout), five
# custom rules, ten transform rules. None of the four phases had an entry point
# ruleset on 2026-12-23, so these create them; nothing is imported.

# --- Zone settings ---

locals {
  zone_settings = {
    always_use_https = "on"
    min_tls_version  = "1.2"
    tls_1_3          = "on"
    ssl              = "strict"
    security_level   = "medium"
  }
}

resource "cloudflare_zone_setting" "this" {
  for_each = local.zone_settings

  zone_id    = var.cloudflare_zone_id
  setting_id = each.key
  value      = each.value
}

# HSTS (decision 8): 6 months, subdomains included (each serves HTTPS: the site and
# admin hostnames through the tunnel, docs on GitHub Pages), not on the preload list.
# nosniff here sends X-Content-Type-Options, so the transform rule leaves it out.
resource "cloudflare_zone_setting" "hsts" {
  zone_id    = var.cloudflare_zone_id
  setting_id = "security_header"
  value = {
    strict_transport_security = {
      enabled            = true
      max_age            = 15552000
      include_subdomains = true
      preload            = false
      nosniff            = true
    }
  }
}

# --- WAF ---

# The Free Managed Ruleset, run explicitly from the zone's entry point
resource "cloudflare_ruleset" "managed" {
  zone_id = var.cloudflare_zone_id
  name    = "rl-onprem managed rules"
  kind    = "zone"
  phase   = "http_request_firewall_managed"

  rules = [{
    description = "Cloudflare Managed Free Ruleset"
    expression  = "true"
    action      = "execute"
    action_parameters = {
      id = "77454fe2d30c4220b5701f6fdfb893ba"
    }
    enabled = true
  }]
}

# XML-RPC is a WordPress endpoint for remote publishing and pingbacks that the site
# does not use, and a common target of password guessing
resource "cloudflare_ruleset" "custom" {
  zone_id = var.cloudflare_zone_id
  name    = "rl-onprem custom rules"
  kind    = "zone"
  phase   = "http_request_firewall_custom"

  rules = [{
    description = "Block xmlrpc.php"
    expression  = "(http.request.uri.path eq \"/xmlrpc.php\")"
    action      = "block"
    enabled     = true
  }]
}

# The Free plan's one rate-limiting rule: more than 5 requests to the login page from
# one IP in 10 seconds are blocked for 10 seconds (429)
resource "cloudflare_ruleset" "rate_limit" {
  zone_id = var.cloudflare_zone_id
  name    = "rl-onprem rate limits"
  kind    = "zone"
  phase   = "http_ratelimit"

  rules = [{
    description = "Limit wp-login.php"
    expression  = "(http.request.uri.path eq \"/wp-login.php\")"
    action      = "block"
    ratelimit = {
      characteristics     = ["cf.colo.id", "ip.src"]
      period              = 10
      requests_per_period = 5
      mitigation_timeout  = 10
    }
    enabled = true
  }]
}

# --- Response headers ---

resource "cloudflare_ruleset" "response_headers" {
  zone_id = var.cloudflare_zone_id
  name    = "rl-onprem response headers"
  kind    = "zone"
  phase   = "http_response_headers_transform"

  rules = [{
    description = "Security headers"
    expression  = "true"
    action      = "rewrite"
    action_parameters = {
      headers = {
        "Referrer-Policy"    = { operation = "set", value = "strict-origin-when-cross-origin" }
        "Permissions-Policy" = { operation = "set", value = "camera=(), microphone=(), geolocation=()" }
        "X-Frame-Options"    = { operation = "set", value = "SAMEORIGIN" }
      }
    }
    enabled = true
  }]
}

# --- DNSSEC, on since the zone was set up, adopted ---

import {
  to = cloudflare_zone_dnssec.this
  id = var.cloudflare_zone_id
}

resource "cloudflare_zone_dnssec" "this" {
  zone_id = var.cloudflare_zone_id
  status  = "active"
}
