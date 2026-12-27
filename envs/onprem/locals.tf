locals {
  cluster_name = "rl-onprem"

  # The virtual IP, held by one healthy control-plane node at a time: the endpoint
  # for both talosctl and the Kubernetes API.
  vip              = "10.10.0.10"
  cluster_endpoint = "https://${local.vip}:6443"

  # Talos 1.14 and Kubernetes 1.36 (spec 2.2, decision 3: the newest minor version
  # Cilium 1.20 is tested on). talos_version is the installer image's tag and the
  # machine configs' version; talosctl in .mise.toml is pinned to the same version, and
  # Renovate raises the two together, with the siderolabs/talos provider, in one pull
  # request that never merges by itself: the nodes move only by talosctl upgrade, one
  # at a time (the envs/onprem README, "Upgrading Talos").
  talos_version      = "v1.14.9"
  kubernetes_version = "1.36.8"

  # Chart versions for the inline manifests.
  cilium_version         = "1.20.5"
  argocd_chart_version   = "10.20.12"
  metrics_server_version = "3.14.0" # chart 3.14.0 is metrics-server 0.9.0
  cert_approver_version  = "v0.12.1"

  # The commit of russetleaf-gitops whose Cilium and Argo CD values the bootstrap
  # renders (step 3.1, decision 2): the same files Argo CD applies, so a fresh
  # bootstrap and Argo CD never differ. Renovate updates it to main's latest commit.
  gitops_values_ref = "d39647ebc3ee70fff0363f375a099426a81e322f" # main

  lan_subnet       = "10.10.0.0/24"
  wireguard_subnet = "10.10.99.0/24"
  gateway          = "10.10.0.1"

  # Talos's default pod subnet; a precondition below checks the rendered config uses it.
  pod_subnet = "10.244.0.0/16"

  # One entry per node: the address its reservation gives it, and the interface and
  # system disk recorded in Part 6 of the Talos nodes setup guide.
  nodes = {
    "rl-onprem-cp01" = {
      address   = "10.10.0.11"
      interface = "enp0s31f6"
      disk      = "/dev/nvme0n1"
      labels    = { role = "secondary" }
    }
    "rl-onprem-cp02" = {
      address   = "10.10.0.12"
      interface = "enp1s0"
      disk      = "/dev/sda"
      labels    = {}
    }
    "rl-onprem-cp03" = {
      address   = "10.10.0.13"
      interface = "eno1"
      disk      = "/dev/nvme0n1"
      labels    = { role = "main" }
    }
  }

  node_subnets = [for node in local.nodes : "${node.address}/32"]
}
