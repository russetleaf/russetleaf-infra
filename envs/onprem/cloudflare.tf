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

  # Dex, the OIDC provider people sign in through (step 4.7; russetleaf-docs spec 4.7,
  # decision 1A): behind Access for people, with public path overrides for the
  # endpoints the API server, Argo CD and Grafana call without a browser, which
  # "skip Access authentication and all Access policy checks" (Cloudflare, "Make
  # specific paths public", https://developers.cloudflare.com/cloudflare-one/
  # access-controls/applications/http-apps/self-hosted-public-app/). "A pattern does
  # not include an implicit wildcard", so each is listed exactly.
  login_hostname     = "login.russetleaf.dev"
  login_public_paths = ["/.well-known/openid-configuration", "/keys", "/token", "/userinfo"]

  # The Service Cilium creates for the Gateway ingress-public (cilium-gateway-<name>
  # in the Gateway's namespace), and its HTTP listener's port. TLS ends at Cloudflare.
  gateway_service = "http://cilium-gateway-ingress-public.ingress.svc.cluster.local:80"

  # The Zero Trust team name (naming standard: the account's name); the team domain,
  # Access's sign-in page, is <team name>.cloudflareaccess.com
  access_team_name = "russetleaf"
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
  auth_domain = "${local.access_team_name}.cloudflareaccess.com"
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

  # Each admin hostname's route also has cloudflared check the Access token
  # (Cf-Access-Jwt-Assertion) against that hostname's Access application before it
  # proxies the request, refusing it with 403 otherwise: "Requires cloudflared to
  # validate the Cloudflare Access JWT prior to proxying traffic to your origin"
  # (Cloudflare, origin parameters, access). cloudflared fetches the signing keys from
  # https://<team name>.cloudflareaccess.com, so it needs egress there on 443 (step 6.3).
  # It covers only requests through the tunnel: a pod, a host on the server network or
  # a WireGuard client that reaches the gateway's Service or NodePort directly is not
  # checked until step 6.3 admits ingress to the gateway from cloudflared only.
  config = {
    ingress = concat(
      [for host in local.site_hostnames : {
        hostname = host
        service  = local.gateway_service
      }],
      [for host in local.admin_hostnames : {
        hostname = host
        service  = local.gateway_service
        origin_request = {
          access = {
            required  = true
            team_name = local.access_team_name
            aud_tag   = [cloudflare_zero_trust_access_application.admin[host].aud]
          }
        }
      }],
      # Dex's machine endpoints carry no Access token (Access's public path overrides
      # let them through), so cloudflared checks none on those exact paths (its rule's
      # path is a regular expression); every other path of login.russetleaf.dev is
      # checked like an admin hostname's. Rules are matched in order.
      [{
        hostname = local.login_hostname
        path     = "^(${join("|", [for p in local.login_public_paths : replace(p, ".", "\\.")])})$"
        service  = local.gateway_service
      }],
      [{
        hostname = local.login_hostname
        service  = local.gateway_service
        origin_request = {
          access = {
            required  = true
            team_name = local.access_team_name
            aud_tag   = [cloudflare_zero_trust_access_application.login.aud]
          }
        }
      }],
      # Anything else that reaches the tunnel is refused.
      [{ service = "http_status:404" }],
    )
  }
}

resource "cloudflare_dns_record" "tunnel" {
  for_each = toset(concat(local.site_hostnames, local.admin_hostnames, [local.login_hostname]))

  zone_id = var.cloudflare_zone_id
  name    = each.value
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.this.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "Cloudflare Tunnel rl-onprem (russetleaf-infra envs/onprem)"
}

# Access: the one-time PIN, emailed only to addresses a policy allows, is the admin
# applications' login; Google (cloudflare-access-notifications.tf), added in step 2.3,
# is first used by step 5.8.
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

# login.russetleaf.dev (step 4.7): the same login method and policy as the admin
# applications, with the public path overrides above on its destination. Whether
# Access logs the requests the overrides let through is not documented, and is
# checked after the apply (russetleaf-docs, the Google setup guide for Dex).
resource "cloudflare_zero_trust_access_application" "login" {
  account_id                = var.cloudflare_account_id
  name                      = local.login_hostname
  type                      = "self_hosted"
  session_duration          = "24h"
  allowed_idps              = [cloudflare_zero_trust_access_identity_provider.one_time_pin.id]
  auto_redirect_to_identity = true
  destinations = [{
    type = "public"
    uri  = local.login_hostname
    overrides = [for path in local.login_public_paths : {
      behavior     = "public"
      path_pattern = path
    }]
  }]
  policies = [{
    id         = cloudflare_zero_trust_access_policy.operator.id
    precedence = 1
  }]
}
