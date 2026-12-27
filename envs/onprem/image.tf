# The Image Factory schematic: Talos with gVisor and Intel's microcode. The nodes were
# started from its Secure Boot ISO, and install and upgrade from its Secure Boot
# installer image, signed with Sidero Labs' keys (ADR 1067).
#
# The kernel arguments turn on the AppArmor security module, so containerd applies its
# default AppArmor profile to every container, and turn SELinux off, since "both
# security modules cannot be enabled at the same time" (ADR 1015; step 6.1 spec,
# decision 5; Sidero Labs' SELinux page). With Secure Boot the image "ignores any
# kernel command line arguments passed to it" and uses the ones embedded in the signed
# image (Sidero Labs' SecureBoot page), so the schematic is the only place they can go:
# changing them gives a new schematic ID and installer image, which reaches each node
# only through talosctl upgrade (the README, "Upgrading Talos").

resource "talos_image_factory_schematic" "this" {
  schematic = yamlencode({
    customization = {
      extraKernelArgs = [
        "security=apparmor",
        "-selinux",
        "selinux=0",
      ]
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
