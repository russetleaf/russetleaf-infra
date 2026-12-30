# Karpenter (Phase 3 plan step 1.5; step 1.5 spec): its IAM roles, instance profile,
# access entry and interruption queue through the module eks-karpenter, and the
# Karpenter Helm release (I1-167). The NodePools and EC2NodeClass are GitOps-side
# (step 2.3), as is WordPress's dedicated NodePool (step 1.4 decision 2,
# answered C 2026-12-29, record pending (docs branch agent/p3-1.4-d2-record)).
#
# Decisions the module's defaults carry: step 1.5 decision 2 (A, decided), the
# interruption rules for Karpenter's documented events with no rebalance rule, and
# step 1.5 decision 3, answered A 2026-12-29 (record pending the operator's PR, docs
# branch agent/p3-1.5-d3-ssm-decided), AmazonSSMManagedInstanceCore off the node role,
# and step 1.4 decision 6 (A, decided 2026-12-29), the session-tag conditions in the
# controller role's trust, with no input. Pending the operator, a module input defaulting
# to the recommendation: step 1.5 decision 4 (controller_instance_profile_write, off,
# A). Step 1.5 decision 1
# (GuardDuty Malware Protection for EC2) is in envs/security.

locals {
  # The version whose reference policy modules/eks-karpenter copies, and the chart's
  # version: one value, so the two never differ. A new version rechecks the policy
  # against that version's reference CloudFormation template before it is merged
  karpenter_version = "1.16.0"
}

module "karpenter" {
  source = "../../modules/eks-karpenter"

  cluster_name      = module.eks.cluster_name
  organization_id   = var.organization_id
  karpenter_version = local.karpenter_version
}

# The controller, two replicas on the system node group only (the chart's default
# anti-affinity spreads them over the two nodes, and its node affinity keeps them off
# nodes Karpenter launches), with the cluster's name and the interruption queue. The
# image comes from public.ecr.aws, the chart's default registry, which step 2.4's
# Restrict Image Registries allow-list admits. Argo CD takes the release over from
# platform/karpenter (step 2.3), so later changes to the values and version are
# ignored here, as for Cilium.
resource "helm_release" "karpenter" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = local.karpenter_version

  values = [yamlencode({
    settings = {
      clusterName       = module.eks.cluster_name
      interruptionQueue = module.karpenter.interruption_queue_name
    }
    replicas = 2
    nodeSelector = {
      "eks.amazonaws.com/nodegroup" = module.eks.node_group_name
    }
    # The service account the Pod Identity association names (module eks-karpenter)
    serviceAccount = {
      name = "karpenter"
    }
  })]

  lifecycle {
    ignore_changes = [values, version]
  }

  # Cilium and the add-ons first, so the controller starts under Cilium, and the
  # Pod Identity association before the pods, so they get the controller role
  depends_on = [module.eks, module.karpenter]
}
