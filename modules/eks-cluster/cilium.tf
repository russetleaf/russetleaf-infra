# Cilium in chaining mode with the VPC CNI (ADR 3003, decision 1 of the step 1.4 spec,
# decided 2026-12-29: B), installed by OpenTofu's Helm provider right after the node
# group exists. The values are the plan's, checked on 2026-12-29 against Cilium's
# pages for the pinned version (1.20):
# - "AWS VPC CNI plugin" chaining: cni.chainingMode=aws-cni, cni.exclusive=false,
#   enableIPv4Masquerade=false, routingMode=native; its limitations name layer 7
#   policy and IPsec, not WireGuard;
# - "WireGuard Transparent Encryption": "When running with the CNI chaining (e.g., AWS
#   VPC CNI plugin)", "set the Helm option cni.enableRouteMTUForCNIChaining to true";
#   the page does not say WireGuard is unsupported with chaining, so WireGuard is on
#   (the spec's stop-and-ask condition is not met).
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
      chainingMode                 = "aws-cni"
      exclusive                    = false
      enableRouteMTUForCNIChaining = true
    }
    enableIPv4Masquerade = false
    routingMode          = "native"
    encryption = {
      enabled = true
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
