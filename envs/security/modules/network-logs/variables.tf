variable "bucket_name" {
  description = "The bucket's name, rl-org-network-logs-<suffix> (naming standard)."
  type        = string
}

variable "source_account_id" {
  description = "The account whose VPC flow logs and Resolver query logs the bucket receives: russetleaf-aws."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.source_account_id))
    error_message = "An AWS account ID is 12 digits."
  }
}

variable "source_region" {
  description = "The Region the flow logs are created in, for the delivery service's aws:SourceArn condition."
  type        = string
  default     = "us-east-1"
}

variable "flow_log_prefix" {
  description = "The key prefix of the flow logs, as modules/vpc-network's flow_log_prefix sets it."
  type        = string
  default     = "vpc-flow-logs"
}

variable "query_log_prefix" {
  description = "The key prefix of the Resolver query logs, as modules/vpc-network's query_log_prefix sets it."
  type        = string
  default     = "resolver-query-logs"
}

variable "retention_days" {
  description = "How long every object is kept, by Object Lock in governance mode and the lifecycle expiry: a year, as the plan sets for the query logs (Phase 3 plan step 1.3)."
  type        = number
  default     = 365
}

variable "access_logs_bucket" {
  description = "Log Archive's access-log bucket, which receives this bucket's server access logs (CIS CloudTrail.7's pattern, Phase 1 step 2.1b decision 10)."
  type        = string
}
