variable "name" {
  description = "The bucket's name, rl-<scope>-<purpose>-<suffix> (naming standard)."
  type        = string
}

variable "versioned" {
  description = "Whether the bucket keeps old versions (ADR 1042)."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "A customer-managed KMS key for SSE-KMS with an S3 Bucket Key; null for SSE-S3."
  type        = string
  default     = null
}

variable "expiration_days" {
  description = "Days after which current objects are deleted; null to keep them."
  type        = number
  default     = null
}

variable "noncurrent_expiration_days" {
  description = "Days after which old versions are deleted; only for a versioned bucket."
  type        = number
  default     = null
}

variable "access_logging" {
  description = "Whether the bucket's server access logs go to access_log_bucket (S3.9); a plain bool, so the plan knows it before the target bucket exists."
  type        = bool
  default     = false
}

variable "access_log_bucket" {
  description = "The bucket that receives this bucket's server access logs, under the prefix <name>/, when access_logging is true."
  type        = string
  default     = null
}

variable "policy_documents" {
  description = "Further bucket policy statements, as JSON policy documents, merged with the TLS-only statement."
  type        = list(string)
  default     = []
}
