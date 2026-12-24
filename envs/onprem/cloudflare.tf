# Cloudflare for rl-onprem (Phase 1 step 4.3; spec decision 1 moved these here from
# step 2.3): the tunnel the cluster's cloudflared opens outwards, its routes into
# Cilium's Gateway, the DNS records that point the site and the admin hostnames at
# it, and Cloudflare Access in front of the admin hostnames. The provider signs in
# with the account API token rl-onprem-opentofu (CLOUDFLARE_API_TOKEN), read from
# Bitwarden in the operator's terminal (README, Part 1).

locals {
  # The public hostnames and the admin hostnames behind Access, named for the
  # service, not the software (naming standard).
  site_hostnames = ["russetleaf.dev", "www.russetleaf.dev"]
  # staging (step 2.3) is behind Access like the admin hostnames; its Gateway route
  # comes with step 5.6, so until then it answers 404.
  admin_hostnames = ["deploy.russetleaf.dev", "monitoring.russetleaf.dev", "network.russetleaf.dev", "staging.russetleaf.dev"]

  # The Service Cilium creates for the Gateway ingress-public (cilium-gateway-<name>
  # in the Gateway's namespace), and its HTTP listener's port. TLS ends at Cloudflare.
  gateway_service = "http://cilium-gateway-ingress-public.ingress.svc.cluster.local:80"
}

# The Zero Trust organization was created in the dashboard (Cloudflare Zero Trust
# setup guide); OpenTofu adopts it rather than creating one.
import {
  to = cloudflare_zero_trust_organization.this
  id = var.cloudflare_account_id
}

# name is the organization's display name; auth_domain is the team domain. Settings
# not given here go back to the provider's defaults on the first apply, so the plan's
# in-place update of this resource is read before applying (README, Cloudflare).
resource "cloudflare_zero_trust_organization" "this" {
  account_id  = var.cloudflare_account_id
  name        = "russetleaf"
  auth_domain = "russetleaf.cloudflareaccess.com"
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "this" {
  account_id = var.cloudflare_account_id
  name       = local.cluster_name
  config_src = "cloudflare"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "this" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "this" {
  account_id = var.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.this.id
  source     = "cloudflare"

  config = {
    ingress = concat(
      [for host in concat(local.site_hostnames, local.admin_hostnames) : {
        hostname = host
        service  = local.gateway_service
      }],
      # Anything else that reaches the tunnel is refused.
      [{ service = "http_status:404" }],
    )
  }
}

resource "cloudflare_dns_record" "tunnel" {
  for_each = toset(concat(local.site_hostnames, local.admin_hostnames))

  zone_id = var.cloudflare_zone_id
  name    = each.value
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.this.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "Cloudflare Tunnel rl-onprem (russetleaf-infra envs/onprem)"
}

# Access: the one-time PIN, emailed only to addresses a policy allows, is the admin
# applications' login; Google Workspace (cloudflare-access-notifications.tf) is added in
# step 2.3 and first used by step 5.8.
resource "cloudflare_zero_trust_access_identity_provider" "one_time_pin" {
  account_id = var.cloudflare_account_id
  name       = "One-time PIN"
  type       = "onetimepin"
  config     = {}
}

resource "cloudflare_zero_trust_access_policy" "operator" {
  account_id = var.cloudflare_account_id
  name       = "operator"
  decision   = "allow"
  include = [{
    email = { email = var.operator_email }
  }]
}

resource "cloudflare_zero_trust_access_application" "admin" {
  for_each = toset(local.admin_hostnames)

  account_id                = var.cloudflare_account_id
  name                      = each.value
  domain                    = each.value
  type                      = "self_hosted"
  session_duration          = "24h"
  allowed_idps              = [cloudflare_zero_trust_access_identity_provider.one_time_pin.id]
  auto_redirect_to_identity = true
  policies = [{
    id         = cloudflare_zero_trust_access_policy.operator.id
    precedence = 1
  }]
}
