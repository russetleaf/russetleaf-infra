variable "site_code" {
  description = "The Region's site code from the naming convention, the scope of the Region's resources (the VPC, subnets, endpoints): rl-<site_code>-<purpose> (naming standard)."
  type        = string
  default     = "use1"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site_code))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "site" {
  description = "The site's code, the scope of the names that belong to the site rather than to its Region (the DNS Firewall and query-log names): rl-<site>-<purpose> (naming standard)."
  type        = string
  default     = "aws"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "cidr_block" {
  description = "The VPC's IPv4 range, outside the on-premises ranges. On a /16, each private subnet takes a /20 from the start of the range (room for the VPC CNI's pod addresses) and each public subnet a /24 right after them."
  type        = string
  default     = "10.30.0.0/16"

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

variable "interface_endpoint_services" {
  description = "AWS services reached through interface VPC endpoints with private DNS, by their short name (com.amazonaws.<region>.<name>): Secrets Manager, SQS and STS. EKS Auth (eks-auth), for EKS Pod Identity, is added only once the step 1.3 spec's pending decision on it is answered (a cost outside the spec; pending the operator)."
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

variable "dns_firewall_block_response" {
  description = "The answer a blocked lookup gets in BLOCK mode: NODATA (the name exists, with no record of that type) or NXDOMAIN (no such name). Decided A, NODATA (step 1.3 spec, decision 3)."
  type        = string
  default     = "NODATA"

  validation {
    condition     = contains(["NODATA", "NXDOMAIN"], var.dns_firewall_block_response)
    error_message = "The block response is NODATA or NXDOMAIN."
  }
}

variable "dns_firewall_fail_open" {
  description = "Whether Resolver lets lookups through unfiltered when DNS Firewall cannot evaluate them; false fails closed. Decided A, fail closed (step 1.3 spec, decision 2)."
  type        = bool
  default     = false
}

variable "dns_firewall_mutation_protection" {
  description = "Whether the rule group's association with the VPC has mutation protection, which stops it being changed or removed until turned off; off lets the demo stack's destroy remove it. Off, as the operator decided (step 1.3 spec, decision 4, answered A)."
  type        = bool
  default     = false
}

variable "dns_firewall_block_managed_threat_lists" {
  description = "Whether rules above the allow-list block AWS's managed lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl. On by default, as the operator decided (step 1.3 spec, decision 5, answered C). The rules take the catch-all rule's mode (dns_firewall_mode) while whether they block from the first demo is pending the operator (the same spec's pending decision 1 of 10 of 2026-12-29)."
  type        = bool
  default     = true
}

variable "dns_firewall_managed_threat_list_ids" {
  description = "The IDs of AWS's managed domain lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl in the Region, keyed by those names (aws route53resolver list-firewall-domain-lists); the module checks each ID against its name. Needed while dns_firewall_block_managed_threat_lists is on."
  type        = map(string)
  default     = {}

  validation {
    condition     = !var.dns_firewall_block_managed_threat_lists || toset(keys(var.dns_firewall_managed_threat_list_ids)) == toset(["AWSManagedDomainsMalwareDomainList", "AWSManagedDomainsBotnetCommandandControl"])
    error_message = "With the managed lists on, give the IDs of exactly AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl."
  }
}

variable "flow_log_aggregation_seconds" {
  description = "The flow logs' maximum aggregation interval, 60 or 600 seconds; 60 matches the 1 minute AWS always uses on Nitro instances. Decided B, 60 seconds (step 1.3 spec, decision 6)."
  type        = number
  default     = 60

  validation {
    condition     = contains([60, 600], var.flow_log_aggregation_seconds)
    error_message = "The aggregation interval is 60 or 600 seconds."
  }
}

variable "dns_firewall_allowed_domains" {
  description = "The domains the stack may look up (plan step 1.3), by exact name except where a service's names are not fixed: the Region's AWS endpoints, the few global AWS endpoints the stack calls, the instances' internal names, GitHub and GHCR, Google sign-in, Slack and the heartbeat service. A wildcard (*.example.com) matches subdomains only. Every name ends with a dot, as DNS Firewall stores it. Decided C: this named list, with AWS's managed malware and botnet lists blocked above it (step 1.3 spec, decision 5)."
  type        = list(string)
  default = [
    # AWS: the Region's endpoints (EKS, EC2, STS, SQS, Secrets Manager, S3, the
    # pricing API Karpenter reads; their host names are not fixed, such as the EKS
    # API's), the global endpoints Karpenter and the SDKs call, S3's global
    # virtual-hosted bucket names, and the instances' internal names in us-east-1
    "*.us-east-1.amazonaws.com.",
    "iam.amazonaws.com.",
    "sts.amazonaws.com.",
    "s3.amazonaws.com.",
    "*.s3.amazonaws.com.",
    "*.ec2.internal.",
    # GitHub (Argo CD's repositories) and GHCR with its blob host (ADR 1004)
    "github.com.",
    "api.github.com.",
    "ghcr.io.",
    "pkg-containers.githubusercontent.com.",
    # Google sign-in (OIDC): the authorization, token, user-info and key endpoints
    "accounts.google.com.",
    "oauth2.googleapis.com.",
    "openidconnect.googleapis.com.",
    "www.googleapis.com.",
    # Slack: the API and incoming webhooks
    "slack.com.",
    "hooks.slack.com.",
    # The heartbeat service (Healthchecks.io's ping host)
    "hc-ping.com.",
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
