# Cilium in chaining mode with the VPC CNI (ADR 3003), with the values of
# modules/eks-cluster and the step 1.4 spec ("Cilium"): cni.chainingMode=aws-cni,
# cni.exclusive=false, enableIPv4Masquerade=false, routingMode=native, Hubble and
# Hubble Relay on, and WireGuard with cni.enableRouteMTUForCNIChaining, which
# Cilium's WireGuard page asks for under CNI chaining. Pass criterion 4 checks it
# with cilium status, cilium connectivity test and cilium encrypt status.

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
      enableRouteMTUForCNIChaining = var.wireguard_enabled
    }
    enableIPv4Masquerade = false
    routingMode          = "native"
    encryption = {
      enabled = var.wireguard_enabled
      type    = "wireguard"
    }
    hubble = {
      enabled = true
      relay = {
        enabled = true
      }
    }
  })]

  depends_on = [
    aws_eks_node_group.system,
    aws_eks_access_policy_association.operator,
  ]
}
