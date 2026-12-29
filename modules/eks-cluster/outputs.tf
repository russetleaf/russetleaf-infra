output "cluster_name" {
  description = "The cluster's name."
  value       = aws_eks_cluster.this.name
}

output "cluster_arn" {
  description = "The cluster's ARN."
  value       = aws_eks_cluster.this.arn
}

output "cluster_endpoint" {
  description = "The API server's endpoint, for the root module's Helm and Kubernetes providers."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  description = "The cluster's CA certificate, base64-encoded."
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "cluster_security_group_id" {
  description = "The security group EKS created for the cluster, which the managed nodes use."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "node_role_arn" {
  description = "The managed node group's role."
  value       = aws_iam_role.node.arn
}

output "secrets_key_arn" {
  description = "The Secrets key's ARN."
  value       = aws_kms_key.secrets.arn
}

output "audit_firehose_role_arn" {
  description = "The Firehose role that writes the audit log, for the Log Archive bucket's policy in envs/security."
  value       = aws_iam_role.firehose.arn
}

output "audit_stream_arn" {
  description = "The audit log's Firehose stream."
  value       = aws_kinesis_firehose_delivery_stream.audit.arn
}

output "node_group_name" {
  description = "The managed node group's name (rl-<site_code>-sys), the node selector that keeps Karpenter's controller on the system nodes."
  value       = aws_eks_node_group.system.node_group_name
}
