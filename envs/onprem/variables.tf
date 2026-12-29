variable "state_passphrase" {
  description = "The passphrase for the state and plan encryption (Bitwarden: OpenTofu russetleaf - state passphrase)."
  type        = string
  sensitive   = true
}

variable "firewall_default_action" {
  description = "The host firewall's default ingress action: block, since 2026-12-15, once the rules were checked from the WireGuard subnet, between the nodes and from a pod with block in Talos's try mode (spec 2.2). accept only while a new rule is checked on a rebuilt cluster."
  type        = string
  default     = "block"

  validation {
    condition     = contains(["accept", "block"], var.firewall_default_action)
    error_message = "firewall_default_action must be accept or block."
  }
}

variable "bootstrap_inline_manifests" {
  description = "Whether Talos applies Cilium, Argo CD and the root Application as inline manifests (ADR 1039): true only for a fresh bootstrap (a rebuild, the disaster drill), set with -var; false once Argo CD manages them (step 3.1, from 2026-12-16), after Talos's hand-over procedure (envs/onprem README)."
  type        = bool
  default     = false
}

variable "kubeconfig_path" {
  description = "Where the cluster's admin kubeconfig is written, mode 600, never inside the repository."
  type        = string
  default     = "~/.kube/config"
}

variable "talosconfig_path" {
  description = "Where the os:admin talosconfig is written, mode 600, never inside the repository."
  type        = string
  default     = "~/.talos/config"
}

variable "cloudflare_account_id" {
  description = "The Cloudflare account russetleaf's ID: not secret, but kept out of the repo, in the Account ID field of the Bitwarden item Cloudflare russetleaf - rl-onprem-opentofu API token (README, Part 1)."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "cloudflare_account_id must be the account's 32-character hexadecimal ID."
  }
}

variable "cloudflare_zone_id" {
  description = "The zone russetleaf.dev's ID, kept with the account ID in the Zone ID field of the same Bitwarden item: the token's DNS permission can read a zone by its ID, but not list zones by name (README, Part 1)."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_zone_id))
    error_message = "cloudflare_zone_id must be the zone's 32-character hexadecimal ID."
  }
}

variable "operator_email" {
  description = "The operator's Workspace address, the only one Cloudflare Access's policy allows; kept out of the public repo, read from the Bitwarden item Google Workspace russetleaf - operator login (README, Part 1)."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("@russetleaf\\.dev$", var.operator_email))
    error_message = "operator_email must be an address on russetleaf.dev."
  }
}

variable "aws_account_id" {
  description = "russetleaf-onprem's account ID, kept out of Git in onprem.auto.tfvars (onprem.auto.tfvars.example)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be the 12-digit ID of russetleaf-onprem."
  }
}

variable "google_oauth_client_id" {
  description = "The Google OAuth client rl-onprem-access's ID, for Access's Google login (Bitwarden: Google Workspace russetleaf - rl-onprem-access OAuth client, username)."
  type        = string
}

variable "google_oauth_client_secret" {
  description = "That client's secret (the same Bitwarden item's password)."
  type        = string
  sensitive   = true
}

variable "slack_onprem_alerts_webhook_url" {
  description = "The #rl-onprem-alerts incoming webhook for Cloudflare's notifications (Bitwarden: Slack russetleaf #rl-onprem-alerts - incoming webhook); a secret, which the provider does not mark sensitive."
  type        = string
  sensitive   = true
}

# Pending inputs of the summary queues (sqs.tf): no default, since the Phase 2 step 1.2
# spec's decisions that set them are pending the operator; each is set in
# onprem.auto.tfvars once its decision is answered.

variable "summary_queue_names" {
  description = "PENDING decision 6 (Phase 2 step 1.2 spec): the names of the production dead-letter queue (prod_dlq), the staging queue (staging) and the staging dead-letter queue (staging_dlq), once the naming standard has rules for them."
  type = object({
    prod_dlq    = string
    staging     = string
    staging_dlq = string
  })

  validation {
    condition     = alltrue([for n in values(var.summary_queue_names) : can(regex("^rl-onprem-[a-z0-9-]{1,70}$", n))])
    error_message = "Each summary queue name must start rl-onprem- and use lower-case letters, digits and hyphens, within SQS's 80 characters."
  }
}

variable "summary_queue_sse" {
  description = "PENDING decision 4 (Phase 2 step 1.2 spec): the summary queues' encryption at rest, sqs for SSE-SQS (option A) or kms for SSE-KMS (options B and C, with summary_queue_kms_key_id)."
  type        = string

  validation {
    condition     = contains(["sqs", "kms"], var.summary_queue_sse)
    error_message = "summary_queue_sse must be sqs or kms."
  }
}

variable "summary_queue_kms_key_id" {
  description = "PENDING decision 4 (Phase 2 step 1.2 spec): the KMS key for SSE-KMS (alias/aws/sqs under option B; option C's customer-managed key is not built yet), or null under SSE-SQS. Set explicitly, even to null."
  type        = string
  nullable    = true
}
