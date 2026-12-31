variable "account_code" {
  description = "The account's code in names (naming standard)."
  type        = string
}

variable "target_bus_arn" {
  description = "Security Tooling's us-east-1 event bus rl-org-security-events."
  type        = string
}

variable "regions" {
  description = "The Regions whose events this account forwards."
  type        = set(string)
}

variable "patterns" {
  description = "The event patterns to forward, by kind; each kind becomes one rule per Region."
  type        = map(string)
}

variable "read_only_kinds" {
  description = "The kinds whose rules also receive CloudTrail's read-only management events (a refused Describe or List call), with the state ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS."
  type        = set(string)
  default     = []
}

variable "guardduty" {
  description = "Whether to forward every GuardDuty finding too (Security Tooling only, the delegated administrator, where every member account's findings arrive)."
  type        = bool
  default     = false
}
