# The cluster's secrets, one machine config per node (Talos 1.14's configuration
# documents, never the deprecated v1alpha1 fields), the apply to each node in
# maintenance mode, the bootstrap and the admin credentials (spec 2.2).

# The cluster's CA keys and tokens. They are generated once with talosctl, kept in
# Bitwarden, and imported (README), so the copy in Bitwarden is the bundle itself;
# replacing them would orphan every node, hence prevent_destroy.
resource "talos_machine_secrets" "this" {
  talos_version = local.talos_version

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [talos_version]
  }
}

data "talos_client_configuration" "this" {
  cluster_name         = local.cluster_name
  client_configuration = talos_machine_secrets.this.client_configuration
  # The nodes' own addresses, never the VIP, which depends on etcd and the API server
  # (Talos's VIP guide).
  endpoints = [for node in local.nodes : node.address]
  nodes     = [for node in local.nodes : node.address]
}

locals {
  # The host firewall (spec 2.2): Talos's control-plane list for a Cilium cluster,
  # with Cilium's own ports. Talos turns each rule into "drop these ports unless the
  # source is in these subnets", whatever the default action, so a port must appear
  # in exactly one rule, listing every source allowed to reach it: in two rules, each
  # rule's drop applies and nothing gets through. Traffic on lo (KubePrism's 7445) is
  # always allowed. A pod reaches its own node with its pod address, but another node
  # with its node's address (Cilium's masquerading in tunnel mode), so the rules for
  # the pod subnet cover only a pod's own node; the Cilium policy in manifests.tf keeps
  # pods off the control ports of every node (decision 5).
  firewall_rules = {
    "rl-onprem-kube-apiserver" = {
      # The API server: the admins, and pods through the kubernetes Service.
      ports    = [6443]
      protocol = "tcp"
      subnets  = [local.lan_subnet, local.wireguard_subnet, local.pod_subnet]
    }
    "rl-onprem-apid" = {
      # Talos's API: the admins only; never pods.
      ports    = [50000]
      protocol = "tcp"
      subnets  = [local.lan_subnet, local.wireguard_subnet]
    }
    "rl-onprem-kubelet-and-hubble" = {
      # The kubelet (the API server, metrics-server) and Hubble's server (Hubble
      # Relay): the nodes and pods. Step 6.3's Cilium policies decide which pods.
      ports    = [10250, 4244]
      protocol = "tcp"
      subnets  = concat(local.node_subnets, [local.pod_subnet])
    }
    "rl-onprem-between-nodes-tcp" = {
      # etcd, trustd and Cilium's health check: the nodes only.
      ports    = ["2379-2380", 50001, 4240]
      protocol = "tcp"
      subnets  = local.node_subnets
    }
    "rl-onprem-metrics" = {
      # Metrics on the host network, for Prometheus (step 4.4): node-exporter (9100),
      # Cilium's agent (9962), operator (9963), Envoy (9964, the gateway's requests)
      # and Hubble (9965). etcd, the controller manager and the scheduler stay on
      # localhost (CIS Kubernetes Benchmark 1.3.7 and 1.4.2), scraped by the Prometheus
      # agent on each node. The nodes and pods; step 6.3's Cilium policies narrow it to
      # Prometheus.
      ports    = [9100, 9962, 9963, 9964, 9965]
      protocol = "tcp"
      subnets  = concat(local.node_subnets, [local.pod_subnet])
    }
    "rl-onprem-between-nodes-udp" = {
      # Cilium's VXLAN and WireGuard: the nodes only.
      ports    = [8472, 51871]
      protocol = "udp"
      subnets  = local.node_subnets
    }
  }

  # A port in two rules of the same protocol would be unreachable (see above).
  firewall_ports = flatten([for rule in values(local.firewall_rules) : [for port in rule.ports : "${rule.protocol}/${port}"]])

  # The documents every node shares.
  common_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeletConfig"
      config = {
        # serverTLSBootstrap: kubelet serving certificates signed by the cluster's CA
        # (ADR 1035). seccompDefault is not set here: it is one of the kubelet fields
        # Talos protects (ProtectedConfigurationFields), and talosctl validate refuses
        # it; the generated config already has defaultRuntimeSeccompProfileEnabled.
        serverTLSBootstrap = true
        podPidsLimit       = 4096
        systemReserved     = { cpu = "250m", memory = "512Mi" }
        kubeReserved       = { cpu = "250m", memory = "512Mi" }
        evictionHard = {
          "memory.available"  = "300Mi"
          "nodefs.available"  = "10%"
          "nodefs.inodesFree" = "5%"
          "imagefs.available" = "15%"
        }
      }
    }),
    # Disk encryption: LUKS2 with a key sealed to the TPM (PCR 7, the Secure Boot
    # state), refused unless Secure Boot is on.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "VolumeConfig"
      name       = "STATE"
      encryption = {
        provider = "luks2"
        keys = [{
          slot = 0
          tpm  = { checkSecurebootStatusOnEnroll = true }
        }]
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "VolumeConfig"
      name       = "EPHEMERAL"
      # 120 GiB, leaving room on the 256 GB (238 GiB) system disks for the 100 GiB
      # local-path volume, the boot partitions and some spare.
      provisioning = { maxSize = "120GiB" }
      encryption = {
        provider = "luks2"
        keys = [{
          slot        = 0
          tpm         = { checkSecurebootStatusOnEnroll = true }
          lockToState = true
        }]
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UserVolumeConfig"
      name       = "local-path-provisioner"
      volumeType = "partition"
      provisioning = {
        diskSelector = { match = "system_disk" }
        minSize      = "100GiB"
        maxSize      = "100GiB"
      }
      encryption = {
        provider = "luks2"
        keys = [{
          slot        = 0
          tpm         = { checkSecurebootStatusOnEnroll = true }
          lockToState = true
        }]
      }
    }),
    # The control plane's metrics for Prometheus (step 4.4): etcd's on 127.0.0.1:2381
    # over HTTP; the controller manager and the scheduler keep Talos's
    # --bind-address=127.0.0.1 (CIS Kubernetes Benchmark 1.3.7 and 1.4.2). A
    # Prometheus agent on each node's host network scrapes all three on localhost
    # (russetleaf-gitops, platform/monitoring/base/control-plane-agent.yaml).
    yamlencode({
      cluster = {
        etcd = { extraArgs = { "listen-metrics-urls" = "http://127.0.0.1:2381" } }
      }
    }),
    # The scheduler ignores --profiling=false when it has a config file, which Talos
    # always gives it, so profiling is turned off in the file (CIS 1.4.1).
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeSchedulerConfig"
      config     = { enableProfiling = false }
    }),
    # Cilium replaces Flannel and kube-proxy.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeFlannelCNIConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeProxyConfig"
      enabled    = false
    }),
    yamlencode({
      apiVersion  = "v1alpha1"
      kind        = "ResolverConfig"
      nameservers = [{ address = local.gateway }]
      # CoreDNS asks the router directly: Talos's forwarding of cluster DNS to the
      # host's resolver breaks CoreDNS with Cilium's eBPF masquerading (Sidero Labs'
      # Cilium guide).
      hostDNS = { forwardKubeDNSToHost = false }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeAuditPolicyConfig"
      configuration = {
        apiVersion = "audit.k8s.io/v1"
        kind       = "Policy"
        rules = [
          # Secrets at the Metadata level only (their body is their contents); the request body
          # for RBAC changes, exec and attach; metadata for the rest (step 2.2 spec).
          {
            level     = "Metadata"
            resources = [{ group = "", resources = ["secrets"] }]
          },
          {
            level     = "Request"
            resources = [{ group = "rbac.authorization.k8s.io" }]
          },
          {
            level     = "Request"
            resources = [{ group = "", resources = ["pods/exec", "pods/attach"] }]
          },
          { level = "Metadata" },
        ]
      }
    }),
    # The API server trusts Dex for people (step 4.7; russetleaf-docs spec 4.7; ADR
    # 1033): Kubernetes' structured authentication, which Talos renders from this
    # document, adding apiVersion apiserver.config.k8s.io/v1beta1 and kind
    # AuthenticationConfiguration (Talos v1.14.0's ControlPlaneAuthenticationController).
    # Talos merges this field by replacing it whole (merge:"replace"), so the
    # anonymous block of Talos's own default, the health endpoints only, is repeated
    # here unchanged. One issuer: Dex at login.russetleaf.dev, reached through
    # Cloudflare's public certificate, so no certificateAuthority. The audience is
    # the static client kubernetes; users are oidc:<email> and groups
    # oidc:<group address>; and the email must be verified, a CEL expression since
    # requiredValue takes only strings. Applied in try mode first (README).
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeAuthenticationConfig"
      configuration = {
        anonymous = {
          enabled    = true
          conditions = [{ path = "/livez" }, { path = "/readyz" }, { path = "/healthz" }]
        }
        jwt = [{
          issuer = {
            url       = "https://login.russetleaf.dev"
            audiences = ["kubernetes"]
          }
          claimMappings = {
            username = { claim = "email", prefix = "oidc:" }
            groups   = { claim = "groups", prefix = "oidc:" }
          }
          claimValidationRules = [{
            expression = "claims.email_verified == true"
            message    = "the email address must be verified"
          }]
        }]
      }
    }),
    # Dex's custom resources encrypted at rest like Secrets (step 4.7, decision 14:
    # A): Dex keeps its token-signing keys and refresh tokens in the group
    # dex.coreos.com, which etcd snapshots would otherwise hold in clear. Talos's
    # generated KubeEtcdEncryptionConfig (v1.14 version contract) already encrypts
    # secrets with one secretbox key named key2, from the bundle's
    # secretbox_encryption_secret (Talos v1.14.8's generate/kubernetes.go; a v1.14
    # bundle holds no AES-CBC secret). Talos merges a list by appending, and
    # config is not merge:"replace", so this patch adds a second entry and leaves
    # the generated one as it is: the same key under the same name, then identity,
    # so objects written before the change stay readable until they are rewritten
    # once (README). Applied in try mode first (README).
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeEtcdEncryptionConfig"
      config = {
        resources = [{
          resources = ["*.dex.coreos.com"]
          providers = [
            {
              secretbox = {
                keys = [{
                  name   = "key2"
                  secret = talos_machine_secrets.this.machine_secrets.secrets.secretbox_encryption_secret
                }]
              }
            },
            { identity = {} },
          ]
        }]
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "NetworkDefaultActionConfig"
      ingress    = var.firewall_default_action
    }),
    join("---\n", [for name, rule in local.firewall_rules : yamlencode({
      apiVersion   = "v1alpha1"
      kind         = "NetworkRuleConfig"
      name         = name
      portSelector = { ports = rule.ports, protocol = rule.protocol }
      ingress      = [for subnet in rule.subnets : { subnet = subnet }]
    })]),
    join("---\n", [for name, manifest in local.inline_manifests : yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeInlineManifestConfig"
      name       = name
      manifest   = manifest
    })]),
  ]
}

data "talos_machine_configuration" "node" {
  for_each = local.nodes

  cluster_name       = local.cluster_name
  cluster_endpoint   = local.cluster_endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = local.talos_version
  kubernetes_version = local.kubernetes_version
  docs               = false
  examples           = false

  config_patches = concat(local.common_patches, [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "HostnameConfig"
      auto       = "off"
      hostname   = each.key
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "LinkConfig"
      name       = each.value.interface
      addresses  = [{ address = "${each.value.address}/24" }]
      routes     = [{ gateway = local.gateway }]
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "Layer2VIPConfig"
      name       = local.vip
      link       = each.value.interface
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UnattendedInstallConfig"
      installer  = { image = local.installer_image }
      provisioning = {
        diskSelector = { match = "disk.dev_path == \"${each.value.disk}\"" }
      }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      labels     = each.value.labels
    }),
  ])
}

locals {
  # Every node runs workloads (ADR 1020): the control-plane NoSchedule taint the
  # generated KubeNodeConfig carries is removed here. A strategic-merge patch cannot
  # delete it (the key's dots break Talos's delete path), so the rendered line is
  # removed, and the preconditions below check that it was there and is gone.
  control_plane_taint = "taints:\n    node-role.kubernetes.io/control-plane: NoSchedule\n"

  machine_configs = {
    for name, config in data.talos_machine_configuration.node :
    name => replace(config.machine_configuration, local.control_plane_taint, "")
  }
}

resource "talos_machine_configuration_apply" "node" {
  for_each = local.nodes

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = local.machine_configs[each.key]
  node                        = each.value.address
  endpoint                    = each.value.address

  timeouts = {
    create = "20m"
  }

  lifecycle {
    precondition {
      condition     = strcontains(data.talos_machine_configuration.node[each.key].machine_configuration, local.control_plane_taint)
      error_message = "The rendered config no longer carries the control-plane taint in the expected form; check how KubeNodeConfig is rendered."
    }
    precondition {
      condition     = !strcontains(local.machine_configs[each.key], "node-role.kubernetes.io/control-plane: NoSchedule")
      error_message = "The control-plane taint is still in the machine config."
    }
    precondition {
      condition     = length(local.firewall_ports) == length(distinct(local.firewall_ports))
      error_message = "A port appears in two firewall rules of the same protocol; Talos would then drop it from every source."
    }
    precondition {
      condition     = strcontains(local.machine_configs[each.key], "- ${local.pod_subnet}")
      error_message = "The rendered config's pod subnet is not local.pod_subnet, which the firewall rule for pods uses."
    }
    precondition {
      # The Dex entry reuses the generated document's key under its name, key2;
      # both are present only if Talos still generates that document with a
      # secretbox key, and no legacy v1alpha1 field, which Talos refuses beside it.
      condition = (
        length(regexall("(?m)^kind: KubeEtcdEncryptionConfig$", local.machine_configs[each.key])) == 1
        && length(regexall("(?m)^ +- name: key2$", local.machine_configs[each.key])) == 2
        && length(regexall("(?m)^ +- '\\*\\.dex\\.coreos\\.com'$", local.machine_configs[each.key])) == 1
        && !strcontains(local.machine_configs[each.key], "EncryptionSecret:")
      )
      error_message = "The rendered KubeEtcdEncryptionConfig is not one document with the generated secretbox key2 for secrets and a second entry for *.dex.coreos.com with the same key name; check how Talos generates it."
    }
  }
}

resource "talos_machine_bootstrap" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.nodes["rl-onprem-cp03"].address
  endpoint             = local.nodes["rl-onprem-cp03"].address

  # Long enough for the install from the installer image and the restart.
  timeouts = {
    create = "30m"
  }

  depends_on = [talos_machine_configuration_apply.node]
}

resource "talos_cluster_kubeconfig" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.nodes["rl-onprem-cp03"].address
  endpoint             = local.nodes["rl-onprem-cp03"].address

  timeouts = {
    create = "30m"
  }

  depends_on = [talos_machine_bootstrap.this]
}

# The admin kubeconfig and the os:admin talosconfig are no longer written to
# files (step 4.7, decision 13: A): OpenTofu forgets the two files without
# deleting them, and the credentials stay readable only as the sensitive
# outputs admin_kubeconfig and admin_talosconfig, which the README pipes into
# Bitwarden without a file. Kept until every state that held the resources has
# been applied; a fresh state never had them, so the blocks then do nothing.
removed {
  from = local_sensitive_file.kubeconfig

  lifecycle {
    destroy = false
  }
}

removed {
  from = local_sensitive_file.talosconfig

  lifecycle {
    destroy = false
  }
}
