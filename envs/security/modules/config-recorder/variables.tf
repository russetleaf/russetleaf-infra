variable "regions" {
  description = "The Regions to record in."
  type        = set(string)
}

variable "bucket_name" {
  description = "Log Archive's Config bucket."
  type        = string
}

variable "kms_key_arn" {
  description = "The Config bucket's KMS key, in Log Archive."
  type        = string
}
