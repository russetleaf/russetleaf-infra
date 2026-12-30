# The queue module's settings, checked with a mocked AWS provider, so the test needs no
# credentials (Phase 2 step 1.2 spec, "Approach"). The mocked apply creates nothing; it
# only fills the computed attributes (the queues' ARNs) that the redrive settings use.

mock_provider "aws" {
  # A mocked policy document's JSON would be a random string, which the queue policy
  # refuses; any valid document serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_sqs_queue" {
    defaults = {
      arn = "arn:aws:sqs:us-east-1:111111111111:rl-test-queue"
    }
  }
}

# The encryption and the dead-letter queue's name have no default: decisions 4 and 6
# of the step 1.2 spec are pending the operator, so every run names them
variables {
  name     = "rl-test-queue"
  dlq_name = "rl-test-queue-dead-letter"
  sse      = "sqs"
}

run "sse_sqs_and_defaults" {
  command = apply

  assert {
    condition     = aws_sqs_queue.this.sqs_managed_sse_enabled && aws_sqs_queue.dlq.sqs_managed_sse_enabled
    error_message = "With sse = sqs, the queue and its dead-letter queue must both use SSE-SQS."
  }

  assert {
    condition     = aws_sqs_queue.this.kms_master_key_id == null && aws_sqs_queue.dlq.kms_master_key_id == null
    error_message = "With sse = sqs, no KMS key may be set."
  }

  assert {
    condition     = aws_sqs_queue.this.name == "rl-test-queue" && aws_sqs_queue.dlq.name == "rl-test-queue-dead-letter"
    error_message = "The queues must take the names given."
  }

  assert {
    condition     = aws_sqs_queue.this.receive_wait_time_seconds == 20 && aws_sqs_queue.this.visibility_timeout_seconds == 300
    error_message = "The queue must long-poll for 20 seconds and hide a message for 300 seconds."
  }

  assert {
    condition     = aws_sqs_queue.this.message_retention_seconds == 345600 && aws_sqs_queue.dlq.message_retention_seconds == 1209600
    error_message = "The queue must keep messages 4 days and the dead-letter queue 14 days."
  }

  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_policy.this.redrive_policy).maxReceiveCount == 5 && jsondecode(aws_sqs_queue_redrive_policy.this.redrive_policy).deadLetterTargetArn == aws_sqs_queue.dlq.arn
    error_message = "The queue must send a message to its dead-letter queue after 5 receives."
  }

  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_allow_policy.dlq.redrive_allow_policy).redrivePermission == "byQueue" && jsondecode(aws_sqs_queue_redrive_allow_policy.dlq.redrive_allow_policy).sourceQueueArns == [aws_sqs_queue.this.arn]
    error_message = "The dead-letter queue must accept messages from its one source queue only."
  }
}

run "tls_only_policy" {
  command = plan

  assert {
    condition = alltrue([
      for doc in [data.aws_iam_policy_document.this, data.aws_iam_policy_document.dlq] :
      anytrue([
        for s in doc.statement :
        s.sid == "DenyInsecureTransport" && s.effect == "Deny" && s.actions == toset(["sqs:*"]) &&
        anytrue([for c in s.condition : c.test == "Bool" && c.variable == "aws:SecureTransport" && c.values == tolist(["false"])]) &&
        anytrue([for p in s.principals : p.type == "*" && p.identifiers == toset(["*"])])
      ])
    ])
    error_message = "Both queue policies must deny every SQS action to every principal over a connection without TLS."
  }
}

run "sse_kms" {
  command = apply

  variables {
    sse                               = "kms"
    kms_key_id                        = "alias/aws/sqs"
    kms_data_key_reuse_period_seconds = 86400
  }

  assert {
    condition     = aws_sqs_queue.this.kms_master_key_id == "alias/aws/sqs" && aws_sqs_queue.dlq.kms_master_key_id == "alias/aws/sqs"
    error_message = "With sse = kms, the queue and its dead-letter queue must both use the key given."
  }

  assert {
    condition     = aws_sqs_queue.this.kms_data_key_reuse_period_seconds == 86400 && aws_sqs_queue.dlq.kms_data_key_reuse_period_seconds == 86400
    error_message = "The data key reuse period must be the one given."
  }
}

run "unknown_sse_refused" {
  command = plan

  variables {
    sse = "none"
  }

  expect_failures = [var.sse]
}

run "kms_without_key_refused" {
  command = plan

  variables {
    sse = "kms"
  }

  expect_failures = [aws_sqs_queue.this]
}

run "key_with_sse_sqs_refused" {
  command = plan

  variables {
    kms_key_id = "alias/aws/sqs"
  }

  expect_failures = [aws_sqs_queue.this]
}
