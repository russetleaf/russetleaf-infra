variable "scope" {
  description = "The scope in every name the module creates, rl-<scope>-<purpose> (naming standard): a site, account or Region site code, such as aws."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.scope))
    error_message = "The scope is a site, account or Region site code: lower-case letters and digits only."
  }
}

variable "kms_key_arn" {
  description = "The customer-managed KMS key that encrypts the topics. Its key policy must include the statements in the kms_key_policy_json output, since CloudWatch alarms cannot publish to a topic encrypted with the AWS managed key for SNS. Taking the key as an input, rather than creating it here, is pending the operator (step 1.7 decision 5)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[0-9a-f-]+$", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN (arn:aws:kms:<region>:<account>:key/<id>)."
  }
}

variable "slack_team_id" {
  description = "The Slack workspace's ID (T…), from the Amazon Q Developer console's Workspace details, once the workspace is authorized there."
  type        = string

  validation {
    condition     = can(regex("^T[A-Z0-9]{8,}$", var.slack_team_id))
    error_message = "slack_team_id must be a Slack workspace ID: T followed by upper-case letters and digits."
  }
}

variable "costs_alerts" {
  description = "Whether the module also creates the costs topic rl-<scope>-costs, its grants to cost_publishers and the #rl-costs channel configuration: Phase 3 step 1.7 decision 2's option B, pending the operator. The default, false, is the spec's recommendation, option A: the costs alerts stay on rl-org-costs in the management account, which AWS Budgets needs (an SNS topic in the budget's own account)."
  type        = bool
  default     = false
}

variable "slack_channel_ids" {
  description = "The IDs (C… or G…) of the private Slack channels: alerts (#rl-aws-alerts, the site's channel), critical (#rl-critical) and, only when costs_alerts is true, costs (#rl-costs)."
  type = object({
    alerts   = string
    critical = string
    costs    = optional(string)
  })

  validation {
    condition     = alltrue([for id in values(var.slack_channel_ids) : id == null || can(regex("^[CG][A-Z0-9]{8,}$", id))])
    error_message = "Each Slack channel ID is C or G followed by upper-case letters and digits."
  }

  validation {
    condition     = var.costs_alerts == (var.slack_channel_ids.costs != null)
    error_message = "slack_channel_ids.costs is given when, and only when, costs_alerts is true (step 1.7 decision 2, pending)."
  }
}

variable "cost_publishers" {
  description = "Only when costs_alerts is true (step 1.7 decision 2's option B, pending): the AWS service principals allowed to publish to the costs topic, such as budgets.amazonaws.com for AWS Budgets."
  type        = list(string)
  default     = ["budgets.amazonaws.com"]
}

variable "alb_arn" {
  description = "The Application Load Balancer's ARN, read from the AWS Load Balancer Controller's load balancer; null for no ALB alarms."
  type        = string
  default     = null

  validation {
    condition     = var.alb_arn == null || can(regex("^arn:aws:elasticloadbalancing:[a-z0-9-]+:[0-9]{12}:loadbalancer/app/[^/]+/[0-9a-f]+$", var.alb_arn))
    error_message = "alb_arn must be an Application Load Balancer ARN (…:loadbalancer/app/<name>/<id>)."
  }
}

variable "alb_5xx_rate_percent" {
  description = "The share of the ALB's requests, in per cent, answered with a 5xx code (by the targets or the ALB) above which the critical alarm fires."
  type        = number
  default     = 5
}

variable "alb_target_response_time_seconds" {
  description = "The 95th percentile of the targets' response time, in seconds, above which the warning alarm fires (the design's page target is under 1 second)."
  type        = number
  default     = 1
}

variable "rds_instance_arns" {
  description = "The RDS DB instances to watch for CPU, free storage and connections, by a short key used in the alarm names (such as primary)."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.rds_instance_arns) : can(regex("^arn:aws:rds:[a-z0-9-]+:[0-9]{12}:db:[a-z][a-z0-9-]*$", arn))])
    error_message = "Each RDS ARN must be a DB instance ARN (…:db:<identifier>)."
  }

  validation {
    condition     = alltrue([for key in keys(var.rds_instance_arns) : can(regex("^[a-z0-9-]+$", key))])
    error_message = "The keys of rds_instance_arns are lower-case words joined by hyphens."
  }
}

variable "rds_replica_arns" {
  description = "The RDS read replicas to watch for replica lag, by a short key used in the alarm names; empty for a Multi-AZ instance with no read replica."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.rds_replica_arns) : can(regex("^arn:aws:rds:[a-z0-9-]+:[0-9]{12}:db:[a-z][a-z0-9-]*$", arn))])
    error_message = "Each RDS replica ARN must be a DB instance ARN (…:db:<identifier>)."
  }

  validation {
    condition     = alltrue([for key in keys(var.rds_replica_arns) : can(regex("^[a-z0-9-]+$", key))])
    error_message = "The keys of rds_replica_arns are lower-case words joined by hyphens."
  }
}

variable "rds_cpu_percent" {
  description = "The average CPU use, in per cent, above which the RDS CPU alarm fires (AWS's recommended alarms: 90)."
  type        = number
  default     = 90
}

variable "rds_allocated_storage_gib" {
  description = "The DB instances' allocated storage, in GiB; the free-storage alarm fires below 10 per cent of it, as AWS's recommended alarms suggest."
  type        = number
  default     = 20
}

variable "rds_max_connections" {
  description = "The DB instances' max_connections; the connections alarm fires above 90 per cent of it, as AWS's recommended alarms suggest."
  type        = number
  default     = 150
}

variable "rds_replica_lag_seconds" {
  description = "The replica lag, in seconds, above which the replica-lag alarm fires (AWS's recommended alarms: no more than 60)."
  type        = number
  default     = 60
}

variable "elasticache_cluster_arns" {
  description = "The ElastiCache nodes (cache clusters, one per node of a replication group) to watch, by a short key used in the alarm names (such as 001)."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.elasticache_cluster_arns) : can(regex("^arn:aws:elasticache:[a-z0-9-]+:[0-9]{12}:cluster:[a-z][a-z0-9-]*$", arn))])
    error_message = "Each ElastiCache ARN must be a cache cluster ARN (…:cluster:<id>)."
  }

  validation {
    condition     = alltrue([for key in keys(var.elasticache_cluster_arns) : can(regex("^[a-z0-9-]+$", key))])
    error_message = "The keys of elasticache_cluster_arns are lower-case words joined by hyphens."
  }
}

variable "elasticache_memory_percent" {
  description = "The average memory use, in per cent of the node's maxmemory, above which the ElastiCache memory alarm fires; AWS's recommended alarms leave it to the workload."
  type        = number
  default     = 80
}

variable "elasticache_evictions" {
  description = "The number of keys evicted in a minute above which the ElastiCache evictions alarm fires, for five minutes in a row; AWS recommends no value, so this is a starting point tuned from the demos' history."
  type        = number
  default     = 100
}
