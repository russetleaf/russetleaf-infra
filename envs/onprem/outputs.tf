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
