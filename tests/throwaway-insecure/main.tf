# A throwaway, deliberately insecure root (step 2.4 acceptance test); never applied.
terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

provider "aws" {
  region = "us-east-1"
}

# Untagged: no default_tags and no tags.
resource "aws_s3_bucket" "public" {
  bucket = "rl-test-insecure-acceptance-0000"
}

# Public: the block-public-access settings off.
resource "aws_s3_bucket_public_access_block" "public" {
  bucket                  = aws_s3_bucket.public.id
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# A policy granting everyone read access.
resource "aws_s3_bucket_policy" "public" {
  bucket = aws_s3_bucket.public.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "PublicRead"
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = "arn:aws:s3:::rl-test-insecure-acceptance-0000/*"
    }]
  })
}
