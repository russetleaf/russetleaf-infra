terraform {
  # 1.11 or later for the ephemeral values and write-only arguments (Phase 3 plan
  # step 1.6); pinned to the repo's OpenTofu minor version
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
}
