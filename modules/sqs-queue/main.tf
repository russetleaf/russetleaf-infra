# A standard SQS queue and its dead-letter queue (Phase 2 step 1.2 spec, "Approach"):
# the redrive policy after max_receive_count receives, the dead-letter queue accepting
# messages from its one source queue only (byQueue), long polling, a visibility timeout
# above the time one summary takes, the encryption at rest given by var.sse set
# explicitly on both queues, and a queue policy on each that denies any request without
# TLS. The project's tags come from the provider's default_tags. The redrive settings
# are separate resources, so neither queue refers to the other's ARN in its own block.

# The provider refuses sqs_managed_sse_enabled beside kms_master_key_id, so the first is
# null, not false, under SSE-KMS
locals {
  kms        = var.sse == "kms"
  sse_sqs    = local.kms ? null : true
  kms_key_id = local.kms ? var.kms_key_id : null
  kms_reuse  = local.kms ? var.kms_data_key_reuse_period_seconds : null
}

resource "aws_sqs_queue" "dlq" {
  name                              = var.dlq_name
  message_retention_seconds         = var.dlq_message_retention_seconds
  sqs_managed_sse_enabled           = local.sse_sqs
  kms_master_key_id                 = local.kms_key_id
  kms_data_key_reuse_period_seconds = local.kms_reuse
}

resource "aws_sqs_queue" "this" {
  name                              = var.name
  visibility_timeout_seconds        = var.visibility_timeout_seconds
  receive_wait_time_seconds         = var.receive_wait_time_seconds
  message_retention_seconds         = var.message_retention_seconds
  sqs_managed_sse_enabled           = local.sse_sqs
  kms_master_key_id                 = local.kms_key_id
  kms_data_key_reuse_period_seconds = local.kms_reuse

  lifecycle {
    precondition {
      condition     = (var.sse == "kms") == (var.kms_key_id != null)
      error_message = "kms_key_id is required when sse is kms, and must be null when sse is sqs."
    }
  }
}

resource "aws_sqs_queue_redrive_policy" "this" {
  queue_url = aws_sqs_queue.this.id
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.this.arn]
  })
}

data "aws_iam_policy_document" "this" {
  source_policy_documents = var.policy_documents

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["sqs:*"]
    resources = [aws_sqs_queue.this.arn]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

data "aws_iam_policy_document" "dlq" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["sqs:*"]
    resources = [aws_sqs_queue.dlq.arn]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_sqs_queue_policy" "this" {
  queue_url = aws_sqs_queue.this.id
  policy    = data.aws_iam_policy_document.this.json
}

resource "aws_sqs_queue_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id
  policy    = data.aws_iam_policy_document.dlq.json
}
