# The Image Factory schematic: Talos with gVisor and Intel's microcode. The nodes were
# started from its Secure Boot ISO, and install and upgrade from its Secure Boot
# installer image, signed with Sidero Labs' keys (ADR 1067).

resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = [
          "siderolabs/gvisor",
          "siderolabs/intel-ucode",
        ]
      }
    }
  })
}

locals {
  installer_image = "factory.talos.dev/metal-installer-secureboot/${talos_image_factory_schematic.this.id}:${local.talos_version}"
}
