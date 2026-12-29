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
  description = "The token cloudflared runs the tunnel with, piped into the Secret cloudflared-tunnel-token by the operator (README); never printed."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.this.token
  sensitive   = true
}

output "media_distribution_id" {
  description = "The media distribution's ID, for envs/security's onprem_media_distribution_id (the suppression of CloudFront.4, .5 and .17, step 5.2 decision 7A)."
  value       = module.media_distribution.distribution_id
}

output "media_distribution_domain_name" {
  description = "The media distribution's own domain name, the target of media.russetleaf.dev's DNS-only CNAME."
  value       = module.media_distribution.distribution_domain_name
}
