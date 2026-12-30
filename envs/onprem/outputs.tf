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

output "tunnel_id" {
  description = "The Cloudflare Tunnel rl-onprem's ID, the target of its DNS records."
  value       = cloudflare_zero_trust_tunnel_cloudflared.this.id
}

output "tunnel_token" {
  description = "The token cloudflared runs the tunnel with; the apply also writes it to the Secrets Manager entry rl/onprem/cloudflared/tunnel-token (secrets.tf); piped into the Secret cloudflared-tunnel-token by the operator until russetleaf-gitops pull request #87's ExternalSecret replaces that step (README); never printed."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  sensitive   = true
}
