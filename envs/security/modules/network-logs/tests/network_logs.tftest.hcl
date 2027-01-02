# The Log Archive bucket for the demo VPC's flow logs and Resolver query logs (Phase 3
# step 1.3), checked on a plan with a mocked AWS provider, so the test needs no
# credentials. The bucket policy's statements are checked from the policy document's
# own inputs, which mocking leaves as written. The account ID below is made up.

mock_provider "aws" {
  # A mocked policy document would be a random string, which the bucket policy
  # refuses; any valid value serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

# A mocked ARN would be a random string
override_resource {
  target = aws_s3_bucket.this
  values = {
    arn = "arn:aws:s3:::rl-org-network-logs-abcd1234"
  }
}

variables {
  bucket_name        = "rl-org-network-logs-abcd1234"
  source_account_id  = "888888888888"
  access_logs_bucket = "rl-org-s3-access-logs-abcd1234"
}

run "bucket" {
  command = plan

  assert {
    condition     = aws_s3_bucket.this.bucket == "rl-org-network-logs-abcd1234" && aws_s3_bucket.this.object_lock_enabled
    error_message = "The bucket has the name it is given, with Object Lock."
  }

  assert {
    condition     = aws_s3_bucket_object_lock_configuration.this.rule[0].default_retention[0].mode == "GOVERNANCE" && aws_s3_bucket_object_lock_configuration.this.rule[0].default_retention[0].days == 365
    error_message = "Object Lock keeps every object for 365 days in governance mode, as the plan sets for the query logs."
  }

  assert {
    condition     = one([for r in aws_s3_bucket_lifecycle_configuration.this.rule : r.expiration[0].days if r.id == "network-logs-archive"]) == 365
    error_message = "The logs expire after a year, matching the retention."
  }

  assert {
    condition     = aws_s3_bucket_versioning.this.versioning_configuration[0].status == "Enabled"
    error_message = "Object Lock needs versioning."
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "Every public access block setting is on."
  }

  assert {
    condition     = aws_s3_bucket_ownership_controls.this.rule[0].object_ownership == "BucketOwnerEnforced"
    error_message = "ACLs are off; the bucket owns every object."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    error_message = "SSE-S3, so the log delivery service needs no KMS permission."
  }

  assert {
    condition     = aws_s3_bucket_logging.this.target_bucket == "rl-org-s3-access-logs-abcd1234" && aws_s3_bucket_logging.this.target_prefix == "rl-org-network-logs-abcd1234/"
    error_message = "The bucket's server access logs go to the access-log bucket under its own name."
  }

  assert {
    condition     = output.bucket_arn == "arn:aws:s3:::rl-org-network-logs-abcd1234"
    error_message = "The bucket's ARN is an output, for envs/aws's log_archive_bucket_arn."
  }
}

run "bucket_policy" {
  command = plan

  assert {
    condition = toset(flatten([for s in data.aws_iam_policy_document.this.statement : s.resources if s.sid == "FlowLogsDeliveryWrite"])) == toset([
      "arn:aws:s3:::rl-org-network-logs-abcd1234/vpc-flow-logs/AWSLogs/aws-account-id=888888888888/*",
    ])
    error_message = "Flow logs are written under vpc-flow-logs/AWSLogs/aws-account-id=<russetleaf-aws>/ only (Hive-compatible prefixes)."
  }

  assert {
    condition = toset(flatten([for s in data.aws_iam_policy_document.this.statement : s.resources if s.sid == "QueryLogsDeliveryWrite"])) == toset([
      "arn:aws:s3:::rl-org-network-logs-abcd1234/resolver-query-logs/AWSLogs/888888888888/*",
      "arn:aws:s3:::rl-org-network-logs-abcd1234/AWSLogs/888888888888/*",
    ])
    error_message = "Query logs are written under AWSLogs/<russetleaf-aws>/, with or without the resolver-query-logs prefix."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.this.statement :
      contains(flatten([for c in s.condition : c.values if c.variable == "aws:SourceAccount"]), "888888888888")
      if contains(["FlowLogsDeliveryWrite", "QueryLogsDeliveryWrite", "LogDeliveryAclCheck"], s.sid)
    ])
    error_message = "Every statement for the delivery service is limited to russetleaf-aws by aws:SourceAccount."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.this.statement :
      alltrue([for p in s.principals : p.type == "Service" && p.identifiers == toset(["delivery.logs.amazonaws.com"])])
      if contains(["FlowLogsDeliveryWrite", "QueryLogsDeliveryWrite", "LogDeliveryAclCheck"], s.sid)
    ])
    error_message = "Only the log delivery service is admitted to write."
  }

  assert {
    condition     = length([for s in data.aws_iam_policy_document.this.statement : s if s.sid == "DenyInsecureTransport" && s.effect == "Deny"]) == 1
    error_message = "Requests without TLS are denied."
  }

  assert {
    condition     = length(data.aws_iam_policy_document.this.statement) == 5
    error_message = "The policy has the five statements of network-logs/main.tf and no other."
  }
}

run "bad_account_id" {
  command = plan

  variables {
    source_account_id = "8888"
  }

  expect_failures = [var.source_account_id]
}
