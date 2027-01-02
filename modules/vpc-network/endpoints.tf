# VPC endpoints (Phase 3 plan step 1.3): an S3 gateway endpoint, which has no charge,
# on the private route tables; and interface endpoints with private DNS for STS, SQS
# (Karpenter's interruption queue) and Secrets Manager, so that traffic to them stays
# inside the VPC and adds no NAT Gateway data charges.
#
# An interface endpoint for the EKS Auth API (eks-auth), for EKS Pod Identity (Phase 3
# step 0.2 decision 2, answer A), is PENDING the operator (the step 1.3 spec's pending
# decision 6 of 10 of 2026-12-29, the eks-auth interface endpoint, a cost outside the spec): it is built
# only when "eks-auth" is added to interface_endpoint_services, off by default; until
# then the Pod Identity Agent reaches the EKS Auth API through the NAT gateways. AWS, "Set up the Amazon EKS Pod
# Identity Agent" (https://docs.aws.amazon.com/eks/latest/userguide/pod-id-agent-setup.html,
# read 2026-12-29): "The nodes where the EKS Pod Identity Agent runs must be able to
# access the EKS Auth API. If you are using private subnets for your nodes, you must
# set up an AWS PrivateLink interface endpoint for the EKS Auth API."

data "aws_region" "current" {}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = aws_route_table.private[*].id

  tags = merge(var.tags, { Name = "${local.prefix}-s3" })
}

resource "aws_security_group" "endpoints" {
  name        = "${local.prefix}-vpce"
  description = "HTTPS from the VPC to the interface VPC endpoints"
  vpc_id      = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${local.prefix}-vpce" })
}

# Inbound HTTPS from the VPC only; no outbound rule, since an endpoint's network
# interface answers connections and starts none
resource "aws_vpc_security_group_ingress_rule" "endpoints_https" {
  security_group_id = aws_security_group.endpoints.id
  description       = "HTTPS from the VPC"
  cidr_ipv4         = aws_vpc.this.cidr_block
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443

  tags = merge(var.tags, { Name = "${local.prefix}-vpce-https" })
}

resource "aws_vpc_endpoint" "interface" {
  for_each = var.interface_endpoint_services

  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${data.aws_region.current.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.endpoints.id]

  tags = merge(var.tags, { Name = "${local.prefix}-${each.key}" })
}
