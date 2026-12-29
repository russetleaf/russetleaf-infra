# Cilium in chaining mode with the VPC CNI (ADR 3003, decision 1 of the step 1.4 spec,
# decided 2026-12-29: B), installed by OpenTofu's Helm provider right after the node
# group exists. The values are the plan's, checked on 2026-12-29 against Cilium's
# pages for the pinned version (1.20):
# - "AWS VPC CNI plugin" chaining: cni.chainingMode=aws-cni, cni.exclusive=false,
#   enableIPv4Masquerade=false, routingMode=native; its limitations name layer 7
#   policy and IPsec, not WireGuard;
# - "WireGuard Transparent Encryption": "When running with the CNI chaining (e.g., AWS
#   VPC CNI plugin)", "set the Helm option cni.enableRouteMTUForCNIChaining to true";
#   the page does not say WireGuard is unsupported with chaining.
# Whether WireGuard is used is pending the operator: it is a cryptographic control,
# decision 9 of the step 1.4 spec (WireGuard between the EKS nodes with Cilium in
# chaining mode; ADR 1001's open items if it stays off). It is var.wireguard_enabled,
# whose default, on, is pending: the recommendation A, subject to the spike.
# ServiceMonitors stay off until step 2.4. Argo CD takes the release over from
# platform/cilium/overlays/aws, so later changes to the values and version are
# ignored here.

resource "helm_release" "cilium" {
  name       = "cilium"
  namespace  = "kube-system"
  repository = "https://helm.cilium.io"
  chart      = "cilium"
  version    = var.cilium_version

  values = [yamlencode({
    cni = {
      chainingMode = "aws-cni"
      exclusive    = false
      # Required with CNI chaining when WireGuard is on (Cilium's WireGuard page)
      enableRouteMTUForCNIChaining = var.wireguard_enabled
    }
    enableIPv4Masquerade = false
    routingMode          = "native"
    # Pending the operator: decision 9 of the step 1.4 spec (cryptography); the default
    # is pending, recommendation A, subject to the spike
    encryption = {
      enabled = var.wireguard_enabled
      type    = "wireguard"
    }
    hubble = {
      enabled = true
      relay = {
        enabled = true
      }
      metrics = {
        serviceMonitor = {
          enabled = false
        }
      }
    }
    prometheus = {
      serviceMonitor = {
        enabled = false
      }
    }
    operator = {
      prometheus = {
        serviceMonitor = {
          enabled = false
        }
      }
    }
  })]

  lifecycle {
    ignore_changes = [values, version]
  }

  depends_on = [aws_eks_node_group.system]
}
