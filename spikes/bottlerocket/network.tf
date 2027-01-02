# The spike's network: the smallest layout EKS accepts with private nodes. Two
# private subnets in two Availability Zones (EKS needs subnets in at least two), one
# public subnet with one NAT gateway for the nodes' egress (image pulls, the Bottlerocket
# host containers, the AVML download), and the VPC excluded from VPC Block Public
# Access for egress only. ADR 1019 allows exclusions "only for the VPCs that need the
# internet"; this one needs egress and nothing inbound. Pending the operator: an
# exclusion in the real account, scoped to the whole VPC, before step 7.15's alert
# exists, is the step 1.4 spec's spike decision 3, built as its option A (option B
# moves it to the NAT gateway's public subnet). The range is the demo VPC's
# (modules/vpc-network), since the spike is destroyed before step 1.3's VPC exists.

# Two zones pinned by ID, which is the same physical zone in every account (zone
# names are mapped per account); use1-az3 is the one us-east-1 zone EKS does not
# place clusters in, so it is not chosen
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "zone-id"
    values = ["use1-az1", "use1-az2"]
  }
}

locals {
  name   = "rl-use1"
  prefix = "rl-use1-bottlerocket"
  zones  = sort(data.aws_availability_zones.available.names)
  # The zone letter in each subnet name (us-east-1b gives b)
  letters = [for z in local.zones : substr(z, length(z) - 1, 1)]
}

resource "aws_vpc" "this" {
  # checkov:skip=CKV2_AWS_11:PENDING the operator: step 1.4 spec, spike decision 4 (VPC flow logs on the spike VPC), built as option A: a throwaway VPC that lives for the spike's sitting only; the demo VPC's flow logs are step 1.3's, in modules/vpc-network
  cidr_block           = "10.30.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${local.prefix}-vpc-test" }
}

# The default security group admits nothing (CIS AWS Foundations 5.4)
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.prefix}-default-test" }
}

# Pending the operator: step 1.4 spec, spike decision 3 (built as option A)
resource "aws_vpc_block_public_access_exclusion" "egress" {
  vpc_id                          = aws_vpc.this.id
  internet_gateway_exclusion_mode = "allow-egress"
  tags                            = { Name = "${local.prefix}-bpa-test" }
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(aws_vpc.this.cidr_block, 4, count.index)
  availability_zone = local.zones[count.index]

  tags = { Name = "${local.prefix}-private-${local.letters[count.index]}-test" }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(aws_vpc.this.cidr_block, 8, 48)
  availability_zone       = local.zones[0]
  map_public_ip_on_launch = false

  tags = { Name = "${local.prefix}-public-${local.letters[0]}-test" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.prefix}-igw-test" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${local.prefix}-nat-${local.letters[0]}-test" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags          = { Name = "${local.prefix}-nat-${local.letters[0]}-test" }

  depends_on = [
    aws_internet_gateway.this,
    aws_vpc_block_public_access_exclusion.egress,
  ]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.prefix}-public-test" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.prefix}-private-test" }
}

resource "aws_route" "private_nat" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this.id
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
