variable "name" {
  description = "The queue's name, rl-<scope>-<purpose> (naming standard)."
  type        = string
}

variable "dlq_name" {
  description = "The dead-letter queue's name. No default: the naming standard has no rule for a dead-letter queue yet (Phase 2 step 1.2 spec, decision 6, pending the operator)."
  type        = string
}

variable "sse" {
  description = "The encryption at rest of both queues: sqs for SSE-SQS, kms for SSE-KMS with kms_key_id. No default: Phase 2 step 1.2 spec, decision 4, pending the operator. Set explicitly on both queues, since SQS's default SSE applies only to a queue created without encryption attributes."
  type        = string

  validation {
    condition     = contains(["sqs", "kms"], var.sse)
    error_message = "sse must be sqs or kms."
  }
}

variable "kms_key_id" {
  description = "The KMS key (ID, ARN or alias) for SSE-KMS; required when sse is kms, and null when sse is sqs."
  type        = string
  default     = null
}

variable "kms_data_key_reuse_period_seconds" {
  description = "How long SQS reuses a data key before calling KMS again, from 60 to 86400 seconds, when sse is kms; null for SQS's default of 300."
  type        = number
  default     = null
}

variable "max_receive_count" {
  description = "Receives after which a message moves to the dead-letter queue (step 1.2 spec, the agent's choice; step 2.6's burst test may change it)."
  type        = number
  default     = 5
}

variable "visibility_timeout_seconds" {
  description = "How long a received message stays hidden: above the roughly one minute the self-hosted model takes per summary (step 1.2 spec), so a message is not delivered twice while it is summarized."
  type        = number
  default     = 300
}

variable "receive_wait_time_seconds" {
  description = "Long polling: how long a receive waits for a message."
  type        = number
  default     = 20
}

variable "message_retention_seconds" {
  description = "How long the queue keeps a message: 4 days."
  type        = number
  default     = 345600
}

variable "dlq_message_retention_seconds" {
  description = "How long the dead-letter queue keeps a message: 14 days, the most SQS allows."
  type        = number
  default     = 1209600
}

variable "policy_documents" {
  description = "Further statements for the queue's policy, as JSON policy documents, merged with the TLS-only statement."
  type        = list(string)
  default     = []
}
