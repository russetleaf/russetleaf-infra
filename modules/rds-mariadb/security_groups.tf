# The database's security groups (spec approach 7): EKS pods to the proxy, the
# proxy to the instance, and, under SECRETS, the proxy to the Secrets Manager
# interface endpoint on 443 to read its secret (the private subnets reach AWS APIs
# through the step 1.3 endpoints); nothing else. With no egress rule of its own, a
# security group created by OpenTofu has none.

resource "aws_security_group" "proxy" {
  # checkov:skip=CKV2_AWS_5:Attached to the RDS Proxy (aws_db_proxy.this vpc_security_group_ids), a resource the check does not know
  name        = "rl-${var.region_site_code}-db-proxy"
  description = "RDS Proxy ${var.name}: from the EKS pods, to the instance"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "rl-${var.region_site_code}-db-proxy" })
}

resource "aws_security_group" "db" {
  name        = "rl-${var.region_site_code}-db"
  description = "RDS instance ${var.name}: from the RDS Proxy only"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "rl-${var.region_site_code}-db" })
}

resource "aws_vpc_security_group_ingress_rule" "proxy_from_clients" {
  for_each = toset(var.client_security_group_ids)

  security_group_id            = aws_security_group.proxy.id
  description                  = "MariaDB over TLS from the EKS pods"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = each.value
}

resource "aws_vpc_security_group_egress_rule" "proxy_to_db" {
  security_group_id            = aws_security_group.proxy.id
  description                  = "MariaDB to the instance"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.db.id
}

# Under SECRETS only: the endpoint's security group must also admit 443 from the
# proxy's group, which the root module adds to modules/network's endpoint group
resource "aws_vpc_security_group_egress_rule" "proxy_to_secrets_manager" {
  # Without the endpoint's group, the proxy's precondition stops the plan instead
  count = !local.iam_auth && var.secrets_manager_endpoint_security_group_id != null ? 1 : 0

  security_group_id            = aws_security_group.proxy.id
  description                  = "HTTPS to the Secrets Manager interface endpoint, for the proxy's secret"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = var.secrets_manager_endpoint_security_group_id
}

resource "aws_vpc_security_group_ingress_rule" "db_from_proxy" {
  security_group_id            = aws_security_group.db.id
  description                  = "MariaDB from the RDS Proxy"
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
  referenced_security_group_id = aws_security_group.proxy.id
}
