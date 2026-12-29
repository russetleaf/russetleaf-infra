output "cluster_name" {
  description = "The spike's cluster, for aws eks update-kubeconfig."
  value       = aws_eks_cluster.this.name
}

output "node_group_release_version" {
  description = "The Bottlerocket AMI release the node group runs, for the spike's result."
  value       = aws_eks_node_group.system.release_version
}

output "addon_versions" {
  description = "The EKS add-on versions installed, for the spike's result."
  value = {
    vpc_cni            = aws_eks_addon.vpc_cni.addon_version
    kube_proxy         = aws_eks_addon.kube_proxy.addon_version
    coredns            = aws_eks_addon.coredns.addon_version
    pod_identity_agent = aws_eks_addon.pod_identity_agent.addon_version
  }
}
