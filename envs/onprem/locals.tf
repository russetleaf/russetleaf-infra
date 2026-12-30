locals {
  cluster_name = "rl-onprem"

  # The virtual IP, held by one healthy control-plane node at a time: the endpoint
  # for both talosctl and the Kubernetes API.
  vip              = "10.10.0.10"
  cluster_endpoint = "https://${local.vip}:6443"

  # Talos 1.14 and Kubernetes 1.36 (spec 2.2, decision 3: the newest minor version
  # Cilium 1.20 is tested on).
  talos_version      = "v1.14.8"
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
  # system disk recorded in Part 6 of the Talos nodes setup guide; its node labels; and
  # its own kernel parameters (sysctls), added to the node's config as a SysctlConfig
  # document when there are any.
  #
  # PENDING (step 6.5 decision 1, the operator's): gVisor only on rl-onprem-cp02 is
  # option B, the recommendation, built as the default. gVisor "requires unprivileged
  # user namespace creation", with the value 11255 its Talos extension's README gives,
  # and the README warns "This disables KSPP best practices setting"; KSPP recommends
  # user.max_user_namespaces = 0, Talos's default. Only rl-onprem-cp02 departs from it,
  # and carries the label russetleaf.dev/gvisor=true that the RuntimeClass gvisor
  # selects (russetleaf-gitops platform/runtime-classes). Option A moves the sysctl and
  # the label to every node; option C removes both.
  #
  # PENDING (step 6.5 decision 3, the operator's): its option B, the recommendation,
  # may add the same user.max_user_namespaces = 11255 to rl-onprem-cp01's and
  # rl-onprem-cp03's sysctls for step 5.2's WordPress pods (hostUsers: false), in place
  # of russetleaf-infra #121's common SysctlConfig document.
  nodes = {
    "rl-onprem-cp01" = {
      address   = "10.10.0.11"
      interface = "enp0s31f6"
      disk      = "/dev/nvme0n1"
      labels    = { role = "secondary" }
      sysctls   = {}
    }
    "rl-onprem-cp02" = {
      address   = "10.10.0.12"
      interface = "enp1s0"
      disk      = "/dev/sda"
      labels    = { "russetleaf.dev/gvisor" = "true" }
      sysctls   = { "user.max_user_namespaces" = "11255" }
    }
    "rl-onprem-cp03" = {
      address   = "10.10.0.13"
      interface = "eno1"
      disk      = "/dev/nvme0n1"
      labels    = { role = "main" }
      sysctls   = {}
    }
  }

  node_subnets = [for node in local.nodes : "${node.address}/32"]
}
