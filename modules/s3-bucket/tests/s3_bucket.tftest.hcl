# The bucket module's settings, checked on a plan with a mocked AWS provider, so the
# test needs no credentials (Phase 1 step 2.4)

mock_provider "aws" {
  # A mocked policy document's JSON would be a random string, which the bucket policy
  # refuses; any valid document serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  name = "rl-test-bucket-abcd1234"
}

run "private_by_default" {
  command = plan

  assert {
    condition     = aws_s3_bucket_public_access_block.this.block_public_acls && aws_s3_bucket_public_access_block.this.block_public_policy && aws_s3_bucket_public_access_block.this.ignore_public_acls && aws_s3_bucket_public_access_block.this.restrict_public_buckets
    error_message = "Block Public Access must be on in all four settings."
  }

  assert {
    condition     = aws_s3_bucket_ownership_controls.this.rule[0].object_ownership == "BucketOwnerEnforced"
    error_message = "Object ownership must be bucket-owner-enforced."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    error_message = "Without a KMS key, the bucket must use SSE-S3."
  }

  assert {
    condition     = length(aws_s3_bucket_versioning.this) == 0 && length(aws_s3_bucket_logging.this) == 0
    error_message = "Versioning and access logging are off unless asked for."
  }
}

run "kms_versioned_logged" {
  command = plan

  variables {
    kms_key_arn                = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    versioned                  = true
    expiration_days            = 30
    noncurrent_expiration_days = 30
    access_logging             = true
    access_log_bucket          = "rl-test-logs"
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "aws:kms" && one(aws_s3_bucket_server_side_encryption_configuration.this.rule).bucket_key_enabled
    error_message = "With a KMS key, the bucket must use SSE-KMS with a Bucket Key."
  }

  assert {
    condition     = length(aws_s3_bucket_versioning.this) == 1 && length(aws_s3_bucket_logging.this) == 1
    error_message = "Versioning and access logging must be on when asked for."
  }

  assert {
    condition     = length(aws_s3_bucket_lifecycle_configuration.this.rule) == 2
    error_message = "A versioned bucket with expiry needs the delete-marker rule too."
  }
}
