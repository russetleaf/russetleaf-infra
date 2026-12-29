variable "site_code" {
  description = "The Region's site code from the naming convention, the scope of every name: rl-<site_code>-<purpose> (naming standard)."
  type        = string
  default     = "use1"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site_code))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "cidr_block" {
  description = "The VPC's IPv4 range. On a /16, each private subnet takes a /19 from the start of the range (room for the VPC CNI's pod addresses) and each public subnet a /22 from the start of its last quarter."
  type        = string
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.cidr_block, 0)) && tonumber(split("/", var.cidr_block)[1]) <= 18
    error_message = "The VPC's range must be a valid IPv4 CIDR of /18 or larger, to hold six subnets."
  }
}

variable "availability_zones" {
  description = "The three Availability Zones the subnets go in, in order a, b, c."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]

  validation {
    condition     = length(var.availability_zones) == 3 && length(distinct(var.availability_zones)) == 3
    error_message = "The network spans exactly three distinct Availability Zones."
  }
}

variable "nat_gateway_count" {
  description = "NAT Gateways, one per Availability Zone from the first; the private subnets of the other zones route through the last one. 1 for the demo (Phase 3 design), 3 for zone-redundant egress; the count is pending the operator's decision (plan step 0.2)."
  type        = number
  default     = 1

  validation {
    condition     = contains([1, 2, 3], var.nat_gateway_count)
    error_message = "The NAT Gateway count is 1, 2 or 3."
  }
}

variable "interface_endpoint_services" {
  description = "AWS services reached through interface VPC endpoints with private DNS, by their short name (com.amazonaws.<region>.<name>)."
  type        = set(string)
  default     = ["secretsmanager", "sqs", "sts"]
}

variable "log_archive_bucket_arn" {
  description = "The ARN of the Log Archive account's bucket that receives the VPC flow logs and Resolver query logs; its bucket policy allows the log delivery service to write from this account."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.log_archive_bucket_arn))
    error_message = "The Log Archive bucket is given by its ARN, arn:aws:s3:::<bucket name>, without a prefix."
  }
}

variable "flow_log_prefix" {
  description = "The key prefix under which the flow logs are written in the Log Archive bucket."
  type        = string
  default     = "vpc-flow-logs"
}

variable "query_log_prefix" {
  description = "The key prefix under which the Resolver query logs are written in the Log Archive bucket."
  type        = string
  default     = "resolver-query-logs"
}

variable "dns_firewall_mode" {
  description = "What DNS Firewall does with a lookup outside the allow-list: ALERT logs it and lets it resolve (the first demo, to complete the list), BLOCK refuses it (plan step 1.3)."
  type        = string
  default     = "ALERT"

  validation {
    condition     = contains(["ALERT", "BLOCK"], var.dns_firewall_mode)
    error_message = "The DNS Firewall mode is ALERT or BLOCK."
  }
}

variable "dns_firewall_allowed_domains" {
  description = "The domains the stack may look up (plan step 1.3): AWS service endpoints and the VPC's internal names, GitHub and GHCR, Google sign-in, Slack and the heartbeat service. A wildcard (*.example.com) matches subdomains only, so the apex is listed too where it is looked up. Every name ends with a dot, as DNS Firewall stores it."
  type        = list(string)
  default = [
    # AWS service endpoints, and the VPC's own internal names
    "amazonaws.com.",
    "*.amazonaws.com.",
    "*.aws.",
    "*.compute.internal.",
    "*.ec2.internal.",
    # GitHub and GHCR (ADR 1004)
    "github.com.",
    "*.github.com.",
    "*.githubusercontent.com.",
    "ghcr.io.",
    # Google sign-in
    "accounts.google.com.",
    "*.googleapis.com.",
    # Slack
    "slack.com.",
    "*.slack.com.",
    # The heartbeat service (Healthchecks.io)
    "hc-ping.com.",
    "healthchecks.io.",
  ]

  validation {
    condition     = alltrue([for d in var.dns_firewall_allowed_domains : endswith(d, ".")])
    error_message = "Every allowed domain ends with a dot."
  }
}

variable "cluster_name" {
  description = "The EKS cluster whose Load Balancer Controller and Karpenter discover the subnets, named by the naming convention."
  type        = string
  default     = "rl-use1"
}

variable "tags" {
  description = "Tags added to every resource the module creates, on top of the provider's default tags."
  type        = map(string)
  default     = {}
}
