output "controller_role_arn" {
  description = "Karpenter's controller role, associated with kube-system/karpenter through Pod Identity."
  value       = aws_iam_role.controller.arn
}

output "node_role_arn" {
  description = "The role of the nodes Karpenter launches."
  value       = aws_iam_role.node.arn
}

output "node_instance_profile_name" {
  description = "The instance profile for step 2.3's EC2NodeClass spec.instanceProfile."
  value       = aws_iam_instance_profile.node.name
}

output "node_ami_family" {
  description = "The AMI family for step 2.3's EC2NodeClass (amiFamily, and the amiSelectorTerms alias in lower case)."
  value       = var.node_ami_family
}

output "interruption_queue_name" {
  description = "The interruption queue's name, for the Helm release's settings.interruptionQueue."
  value       = aws_sqs_queue.interruption.name
}

output "interruption_queue_arn" {
  description = "The interruption queue's ARN."
  value       = aws_sqs_queue.interruption.arn
}
