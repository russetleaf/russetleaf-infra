# russetleaf.dev's security.txt (RFC 9116; project review 2026-12-27, finding 9o). "For
# web-based services, organizations MUST place the "security.txt" file under the
# "/.well-known/" path", and a file applies only to the domain it is fetched from, so
# the docs site's file does not cover russetleaf.dev. Cloudflare's Free plan has no
# Snippets and no custom error rules, so a Worker (Workers Free: 100,000 requests a
# day) answers on this one path, before the request reaches the tunnel; any other path
# goes to the origin as before. The file is security-txt/security.txt, with the docs
# site's Contact, Expires, Preferred-Languages and Policy and its own Canonical; both
# files are renewed together by the plan's yearly task ("Renew security.txt").

resource "cloudflare_workers_script" "security_txt" {
  account_id         = var.cloudflare_account_id
  script_name        = "rl-onprem-security-txt"
  main_module        = "worker.mjs"
  compatibility_date = "2026-12-15"
  content = templatefile("${path.module}/security-txt/worker.mjs.tftpl", {
    security_txt = file("${path.module}/security-txt/security.txt")
  })
}

# The route matches this path exactly, with no query string ("the only way to have a
# route pattern match URLs with query parameters is to terminate it with a wildcard")
resource "cloudflare_workers_route" "security_txt" {
  zone_id = var.cloudflare_zone_id
  pattern = "russetleaf.dev/.well-known/security.txt"
  script  = cloudflare_workers_script.security_txt.script_name
}

# Only the route serves it: not the account's workers.dev subdomain, nor preview URLs
resource "cloudflare_workers_script_subdomain" "security_txt" {
  account_id       = var.cloudflare_account_id
  script_name      = cloudflare_workers_script.security_txt.script_name
  enabled          = false
  previews_enabled = false
}
