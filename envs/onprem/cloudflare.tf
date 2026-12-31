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

  # Machine endpoints (step 7.15, decision 1: A): aws-events receives the security
  # events Firehose rl-org-security-events pushes from Security Tooling, routed by the
  # HTTPRoute alloy in logging-aws to Alloy's loki.source.awsfirehose. Its Cloudflare
  # Access application and service token are made by hand while it is checked whether
  # Access accepts the token from X-Amz-Firehose-Access-Key (the hand-off); Alloy
  # checks Firehose's access key in either case.
  # PENDING the operator: the step 7.15 spec's decision 6 of 14, how Access lets
  # Firehose through if the single-header token is not passed on (a Bypass policy on
  # the push path's application, or an application on the whole hostname with a public
  # path override). The tunnel route and DNS record here are the same either way; the
  # Access application made by hand, and any later code for it, follow the answer.
  ingest_hostnames = ["aws-events.russetleaf.dev"]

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
      [for host in local.ingest_hostnames : {
        hostname = host
        service  = local.gateway_service
      }],
      # Anything else that reaches the tunnel is refused.
      [{ service = "http_status:404" }],
    )
  }
}

resource "cloudflare_dns_record" "tunnel" {
  for_each = toset(concat(local.site_hostnames, local.admin_hostnames, local.ingest_hostnames))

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
