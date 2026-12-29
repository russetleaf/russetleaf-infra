# The aws.russetleaf.dev network (Phase 3 plan step 1.3): a VPC across three
# Availability Zones, a public and a private subnet in each, an Internet Gateway, a
# NAT Gateway in each zone (step 1.3 spec, decision 1, answered B), the
# default security group with no rules, and the subnet tags by which the AWS Load
# Balancer Controller and Karpenter find the subnets. The endpoints, the logs and DNS
# Firewall are in their own files.

locals {
  # Names (step 1.3 spec, "Names"): the Region's resources take its site code, the
  # DNS Firewall and query-log names the site's
  prefix      = "rl-${var.site_code}"
  site_prefix = "rl-${var.site}"
  letters     = ["a", "b", "c"]

  # Private subnets: a /20 each (on a /16) from the start of the range, for the nodes
  # and the VPC CNI's pod addresses; public subnets: a /24 each right after them, for
  # the load balancers and the NAT Gateways (step 1.3 spec, "Addressing")
  private_cidrs = [for i in range(3) : cidrsubnet(var.cidr_block, 4, i)]
  public_cidrs  = [for i in range(3) : cidrsubnet(var.cidr_block, 8, 48 + i)]
}

resource "aws_vpc" "this" {
  cidr_block           = var.cidr_block
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(var.tags, { Name = "${local.prefix}-vpc" })

  # Tags set outside OpenTofu stay as they are: the demo workflow's start time, and
  # the incident runbook's forensic hold, which no apply may clear
  lifecycle {
    ignore_changes = [tags["DemoStartedAt"], tags["ForensicHold"]]
  }
}

# The default security group with no rules (Security Hub CSPM control EC2.2): nothing
# can use it to reach anything
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${local.prefix}-default-closed" })
}

resource "aws_subnet" "public" {
  count = 3

  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false

  tags = merge(var.tags, {
    Name = "${local.prefix}-public-${local.letters[count.index]}"
    # Internet-facing load balancers (AWS Load Balancer Controller subnet discovery)
    "kubernetes.io/role/elb" = "1"
  })
}

resource "aws_subnet" "private" {
  count = 3

  vpc_id            = aws_vpc.this.id
  cidr_block        = local.private_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = merge(var.tags, {
    Name = "${local.prefix}-private-${local.letters[count.index]}"
    # Internal load balancers (AWS Load Balancer Controller subnet discovery)
    "kubernetes.io/role/internal-elb" = "1"
    # The subnets Karpenter launches nodes in (its EC2NodeClass subnetSelectorTerms)
    "karpenter.sh/discovery" = var.cluster_name
  })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${local.prefix}-igw" })
}

# One NAT Gateway and Elastic IP in each zone's public subnet, so that a zone's failure
# costs only that zone's egress (step 1.3 spec, decision 1, answered B). AWS, NAT
# gateway basics (https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html):
# "To improve resiliency, create a NAT gateway in each Availability Zone, and configure
# your routing to ensure that resources use the NAT gateway in the same Availability
# Zone."
resource "aws_eip" "nat" {
  count = 3

  domain = "vpc"

  tags = merge(var.tags, { Name = "${local.prefix}-nat-${local.letters[count.index]}" })

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = 3

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = merge(var.tags, { Name = "${local.prefix}-nat-${local.letters[count.index]}" })

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${local.prefix}-rt-public" })
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count = 3

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  count = 3

  vpc_id = aws_vpc.this.id

  tags = merge(var.tags, { Name = "${local.prefix}-rt-private-${local.letters[count.index]}" })
}

# Each private route table sends internet traffic to its own zone's NAT Gateway
resource "aws_route" "private_nat" {
  count = 3

  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[count.index].id
}

resource "aws_route_table_association" "private" {
  count = 3

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}
