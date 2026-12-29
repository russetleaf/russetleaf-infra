output "vpc_id" {
  description = "The VPC's ID."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "The VPC's IPv4 range."
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "The public subnets' IDs, in zone order a, b, c."
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "The private subnets' IDs, in zone order a, b, c."
  value       = aws_subnet.private[*].id
}

output "private_route_table_ids" {
  description = "The private route tables' IDs, in zone order a, b, c."
  value       = aws_route_table.private[*].id
}

output "nat_gateway_ids" {
  description = "The NAT Gateways' IDs."
  value       = aws_nat_gateway.this[*].id
}

output "endpoint_security_group_id" {
  description = "The security group of the interface VPC endpoints."
  value       = aws_security_group.endpoints.id
}

output "dns_firewall_rule_group_id" {
  description = "The DNS Firewall rule group associated with the VPC."
  value       = aws_route53_resolver_firewall_rule_group.this.id
}
