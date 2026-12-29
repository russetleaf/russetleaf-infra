# Falco for pass criterion 2: the falco chart at the version the Phase 1 step 7.1 spec
# pins (9.2.2, Falco 0.45.2), with the modern eBPF driver in least-privileged mode, as
# on premises. wait is off, so a driver failure leaves the pods for the guide to read
# instead of failing the apply. If the driver fails in least-privileged mode, the
# guide records it and tries once with falco_least_privileged=false, only to learn
# whether privileges are the cause; running Falco privileged on EKS would be a
# departure from step 7.1's plan, which goes to the operator.

variable "falco_version" {
  description = "The falco Helm chart version, as the Phase 1 step 7.1 spec pins it."
  type        = string
  default     = "9.2.2"
}

variable "falco_least_privileged" {
  description = "driver.modernEbpf.leastPrivileged: true as planned; false only for the guide's one diagnostic retry."
  type        = bool
  default     = true
}

resource "helm_release" "falco" {
  name             = "falco"
  namespace        = "falco"
  create_namespace = true
  repository       = "https://falcosecurity.github.io/charts"
  chart            = "falco"
  version          = var.falco_version
  wait             = false

  values = [yamlencode({
    driver = {
      kind = "modern_ebpf"
      modernEbpf = {
        leastPrivileged = var.falco_least_privileged
      }
    }
    # Alerts written to the pod's log at once, for the guide's check
    tty = true
  })]

  depends_on = [aws_eks_addon.coredns]
}
