# One account's AWS Config recording in both Regions (Phase 1 step 2.1b spec, decision
# 7): the service-linked role, a recorder and a delivery channel to Log Archive's
# Config bucket in each Region. "You can have only one customer managed configuration
# recorder for each AWS account for each AWS Region", and there is no organization-wide
# recorder outside Systems Manager Quick Setup, so each account gets its own.

terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

# Config.1 requires recording "uses the service-linked AWS Config role"
resource "aws_iam_service_linked_role" "config" {
  aws_service_name = "config.amazonaws.com"
}

resource "aws_config_configuration_recorder" "this" {
  # checkov:skip=CKV2_AWS_48:Every supported type is recorded; the global IAM types once, in us-east-1, as AWS recommends, so the us-west-2 recorder leaves them out on purpose
  for_each = var.regions

  region   = each.key
  name     = "default"
  role_arn = aws_iam_service_linked_role.config.arn

  # Every supported type, so Config.1 passes now and as AWS adds controls; the global
  # IAM types only in us-east-1: "To prevent duplicate configuration items (CIs), you
  # should consider only recording the global IAM resource types one time in one of the
  # supported Regions."
  recording_group {
    all_supported                 = true
    include_global_resource_types = each.key == "us-east-1"
  }

  recording_mode {
    recording_frequency = "CONTINUOUS"
  }
}

resource "aws_config_delivery_channel" "this" {
  for_each = var.regions

  region         = each.key
  name           = "default"
  s3_bucket_name = var.bucket_name
  s3_kms_key_arn = var.kms_key_arn

  snapshot_delivery_properties {
    delivery_frequency = "TwentyFour_Hours"
  }

  depends_on = [aws_config_configuration_recorder.this]
}

resource "aws_config_configuration_recorder_status" "this" {
  for_each = var.regions

  region     = each.key
  name       = aws_config_configuration_recorder.this[each.key].name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}
