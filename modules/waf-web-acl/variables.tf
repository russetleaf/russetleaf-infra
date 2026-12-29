variable "name" {
  description = "The web ACL's name, rl-<scope>-<purpose> (naming standard), such as rl-aws-edge or rl-aws-alb."
  type        = string

  validation {
    condition     = can(regex("^rl-[a-z0-9]+(-[a-z0-9]+)+$", var.name)) && length(var.name) <= 63
    error_message = "name must be rl-<scope>-<purpose> in lower case, at most 63 characters."
  }
}

variable "scope" {
  description = "CLOUDFRONT for a distribution's web ACL (created in us-east-1, as CloudFront requires), or REGIONAL for a load balancer's, in the provider's Region."
  type        = string

  validation {
    condition     = contains(["CLOUDFRONT", "REGIONAL"], var.scope)
    error_message = "scope must be CLOUDFRONT or REGIONAL."
  }
}

variable "description" {
  description = "The web ACL's description."
  type        = string
  default     = null
}

variable "rules" {
  description = "Which rules the web ACL has. The defaults are the edge's five; the ALB's web ACL also turns on wordpress, php, sql_database and anonymous_ip."
  type = object({
    ip_reputation    = optional(bool, true)
    anonymous_ip     = optional(bool, false)
    known_bad_inputs = optional(bool, true)
    core_rule_set    = optional(bool, true)
    sql_database     = optional(bool, false)
    php              = optional(bool, false)
    wordpress        = optional(bool, false)
    login_rate_limit = optional(bool, true)
    block_xmlrpc     = optional(bool, true)
  })
  default = {}
}

variable "count_rules" {
  description = "Rules, by their key in var.rules, that only count matching requests instead of blocking them: anonymous_ip on the ALB, or one edge rule during a load test."
  type        = set(string)
  default     = []

  validation {
    condition = alltrue([for r in var.count_rules : contains([
      "ip_reputation", "anonymous_ip", "known_bad_inputs", "core_rule_set", "sql_database",
      "php", "wordpress", "login_rate_limit", "block_xmlrpc",
    ], r)])
    error_message = "count_rules may name only keys of var.rules."
  }
}

# No rule inside a managed group counts by default. The edge's caller sets
# { core_rule_set = ["SizeRestrictions_BODY"] }: spec 1.2 decision 3, decided A on
# 2026-12-29 (russetleaf-docs #558), an accepted deviation in the statement of
# applicability (control 8.21). The ALB's web ACL keeps the rule blocking unless the
# operator decides otherwise (step 1.7 spec, pending decision)
variable "managed_rule_count_overrides" {
  description = "Individual rules inside a managed rule group, by the group's key in var.rules, set to count instead of their own action; none by default. The edge's caller sets core_rule_set = [\"SizeRestrictions_BODY\"] (spec 1.2 decision 3, decided A, russetleaf-docs #558)."
  type        = map(list(string))
  default     = {}
}

variable "login_rate_limit" {
  description = "Requests to /wp-login.php allowed from one IP address in each evaluation window before the rate-based rule blocks it; AWS WAF's minimum is 10."
  type        = number
  default     = 100

  validation {
    condition     = var.login_rate_limit >= 10
    error_message = "login_rate_limit must be at least 10, AWS WAF's minimum."
  }
}

variable "login_rate_window_seconds" {
  description = "The rate-based rule's evaluation window in seconds: 60, 120, 300 or 600."
  type        = number
  default     = 300

  validation {
    condition     = contains([60, 120, 300, 600], var.login_rate_window_seconds)
    error_message = "login_rate_window_seconds must be 60, 120, 300 or 600."
  }
}

variable "max_rules" {
  description = "The most rules the web ACL may hold, checked before any change; 5 for a distribution on CloudFront's flat-rate Free plan, null for no limit."
  type        = number
  default     = null
}

variable "logging" {
  description = "Whether the web ACL's request logs go to log_destination_arn; a plain bool, so the plan knows it before the destination exists. Off on the Free plan, which has no WAF logs."
  type        = bool
  default     = false
}

variable "log_destination_arn" {
  description = "Where the request logs go when logging is true: a CloudWatch log group, S3 bucket or Firehose stream whose name starts aws-waf-logs-."
  type        = string
  default     = null
}
