variable "account_code" {
  description = "The account's code in names (naming standard)."
  type        = string
}

variable "target_bus_arn" {
  description = "Security Tooling's us-east-1 default event bus."
  type        = string
}

variable "regions" {
  description = "The Regions whose events this account forwards."
  type        = set(string)
}

variable "signin_pattern" {
  description = "The event pattern of the sign-ins to forward."
  type        = string
}

variable "guardduty" {
  description = "Whether to forward GuardDuty findings too (Security Tooling's other Regions only)."
  type        = bool
  default     = false
}
