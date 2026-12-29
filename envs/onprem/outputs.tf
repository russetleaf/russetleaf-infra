output "schematic_id" {
  description = "The Image Factory schematic's ID."
  value       = talos_image_factory_schematic.this.id
}

output "installer_image" {
  description = "The Secure Boot installer image the nodes install and upgrade from."
  value       = local.installer_image
}

output "machine_configs" {
  description = "Each node's rendered machine config, for talosctl validate --mode metal --strict."
  value       = local.machine_configs
  sensitive   = true
}

output "admin_kubeconfig" {
  description = "The Talos-generated admin kubeconfig (break-glass), for the Bitwarden item rl-onprem - break-glass kubeconfig; the step that pipes it there waits on the operator (step 4.7 spec, decision 13). Never written to a file or printed."
  value       = talos_cluster_kubeconfig.this.kubeconfig_raw
  sensitive   = true
}

output "admin_talosconfig" {
  description = "The os:admin talosconfig, for the Bitwarden item rl-onprem - talosconfig; the step that pipes it there waits on the operator (step 4.7 spec, decision 13). Never written to a file or printed."
  value       = data.talos_client_configuration.this.talos_config
  sensitive   = true
}

output "tunnel_id" {
  description = "The Cloudflare Tunnel rl-onprem's ID, the target of its DNS records."
  value       = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "tunnel_token" {
  description = "The token cloudflared runs the tunnel with, piped into the Secret cloudflared-tunnel-token by the operator (README); never printed."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  sensitive   = true
}
