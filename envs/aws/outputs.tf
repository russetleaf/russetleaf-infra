# The network's values that the later steps' resources in this root read (the EKS
# cluster in step 1.4, the databases and caches in step 1.6)

output "vpc_id" {
  description = "The demo VPC's ID."
  value       = module.network.vpc_id
}

output "private_subnet_ids" {
  description = "The private subnets' IDs, in zone order a, b, c: the nodes, databases and caches."
  value       = module.network.private_subnet_ids
}

output "public_subnet_ids" {
  description = "The public subnets' IDs, in zone order a, b, c: the internet-facing load balancer."
  value       = module.network.public_subnet_ids
}

output "endpoint_security_group_id" {
  description = "The interface endpoints' security group."
  value       = module.network.endpoint_security_group_id
}

output "eks_cluster_name" {
  description = "The EKS cluster's name, for demo-up's `aws eks update-kubeconfig` and the later steps."
  value       = module.eks.cluster_name
}

output "eks_audit_firehose_role_arn" {
  description = "The Firehose role that writes the cluster's audit log, which envs/security's Kubernetes audit bucket policy admits under the prefix rl-aws/."
  value       = module.eks.audit_firehose_role_arn
}

output "karpenter_node_instance_profile_name" {
  description = "The instance profile for step 2.3's EC2NodeClass spec.instanceProfile."
  value       = module.karpenter.node_instance_profile_name
}

output "karpenter_node_role_arn" {
  description = "The role of the nodes Karpenter launches."
  value       = module.karpenter.node_role_arn
}

output "karpenter_interruption_queue_name" {
  description = "Karpenter's interruption queue."
  value       = module.karpenter.interruption_queue_name
}

output "argocd_chart_version" {
  description = "The argo-cd chart version installed at this demo-up."
  value       = module.argocd.chart_version
}
