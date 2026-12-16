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
