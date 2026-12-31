# Argo CD on rl-use1 (Phase 3 plan step 1.8; step 1.8 spec), through the module
# eks-argocd: the argocd namespace, the notifications Secret written from Secrets
# Manager without passing through the state, the argo-cd chart at envs/onprem's
# version, and the root Application on russetleaf-gitops's bootstrap/aws.

locals {
  # The commit of russetleaf-gitops whose Argo CD values this root reads: fb1e97b, the
  # head of russetleaf-gitops #75 (agent/p3-1.8-argocd-aws) on 2026-12-30, which adds
  # platform/argocd/overlays/aws/values.yaml, not yet on main. Merge order: #75 merges
  # first; then a pull request here moves this ref to #75's merge commit on main, after
  # which Renovate keeps it current as it does envs/onprem's
  gitops_values_ref = "fb1e97be576ccb93ba2db6e99ca121a8b07f4344" # agent/p3-1.8-argocd-aws

  # The on-premises values, then the AWS overlay on top (modules/eks-argocd)
  argocd_values = [
    data.http.gitops_values["onprem"].response_body,
    data.http.gitops_values["aws"].response_body,
  ]
}

data "http" "gitops_values" {
  for_each = toset(["onprem", "aws"])

  url = "https://raw.githubusercontent.com/russetleaf/russetleaf-gitops/${local.gitops_values_ref}/platform/argocd/overlays/${each.key}/values.yaml"

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Could not fetch Argo CD's ${each.key} values from russetleaf-gitops at the pinned commit."
    }
  }
}

module "argocd" {
  source = "../../modules/eks-argocd"

  values = local.argocd_values

  # After Cilium and Karpenter, so Argo CD's pods start under Cilium on the system
  # nodes
  depends_on = [module.eks, helm_release.karpenter]
}
