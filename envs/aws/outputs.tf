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
