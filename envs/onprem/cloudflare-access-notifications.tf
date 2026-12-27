# Google as a login method for Cloudflare Access, and Cloudflare's notifications to
# #rl-onprem-alerts (Phase 1 step 2.3 spec, decisions 9 and 10).

# Cloudflare's generic Google login method, with the internal OAuth client
# rl-onprem-access in the Google Cloud project russetleaf (Cloudflare Zero Trust setup
# guide, Part 5): its consent screen's Internal audience admits only russetleaf.dev
# accounts, and the Access policies admit only the operator's address. It replaced the
# Google Workspace method (type google-apps), whose Test failed to fetch group
# information on 2026-12-24 and 2026-12-26 although every documented setup step was
# done; the generic method reads no groups, which no policy uses (improvement I1-28,
# decision log 2026-12-26). The admin applications keep the one-time PIN until
# step 5.8.
resource "cloudflare_zero_trust_access_identity_provider" "google" {
  account_id = var.cloudflare_account_id
  name       = "Google"
  type       = "google"
  config = {
    client_id     = var.google_oauth_client_id
    client_secret = var.google_oauth_client_secret
  }
}

# --- Notifications (alert types as available_alerts listed them, 2026-12-24) ---

resource "cloudflare_notification_policy_webhooks" "onprem_alerts" {
  account_id = var.cloudflare_account_id
  name       = "rl-onprem-alerts"
  url        = var.slack_onprem_alerts_webhook_url
}

locals {
  notification_policies = {
    "rl-onprem-tunnel-health" = {
      alert_type  = "tunnel_health_event"
      description = "The tunnel rl-onprem changes health"
      filters     = { tunnel_id = [cloudflare_zero_trust_tunnel_cloudflared.this.id] }
    }
    "rl-onprem-tunnel-changes" = {
      alert_type  = "tunnel_update_event"
      description = "A tunnel is created or deleted in the account"
      filters     = null
    }
    "rl-onprem-ddos" = {
      alert_type  = "dos_attack_l7"
      description = "Cloudflare mitigates an HTTP DDoS attack on russetleaf.dev"
      filters     = null
    }
  }
}

resource "cloudflare_notification_policy" "onprem" {
  for_each = local.notification_policies

  account_id  = var.cloudflare_account_id
  name        = each.key
  description = each.value.description
  alert_type  = each.value.alert_type
  enabled     = true
  filters     = each.value.filters
  mechanisms = {
    webhooks = [{ id = cloudflare_notification_policy_webhooks.onprem_alerts.id }]
  }
}
