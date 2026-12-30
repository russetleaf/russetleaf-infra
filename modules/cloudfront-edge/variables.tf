variable "scope" {
  description = "The naming standard's scope for every name the module builds (rl-<scope>-<purpose>): aws for aws.russetleaf.dev."
  type        = string
  default     = "aws"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.scope))
    error_message = "scope must be lower-case letters and digits."
  }
}

variable "domain_name" {
  description = "The site's hostname and its Route 53 hosted zone, delegated from the parent zone at Cloudflare."
  type        = string
  default     = "aws.russetleaf.dev"
}

variable "origin_domain_name" {
  description = "The ALB origin's hostname, inside domain_name; the demo stack's record points it at the ALB."
  type        = string
  default     = "origin.aws.russetleaf.dev"
}

variable "origin_certificate_region" {
  description = "The ALB's Region, where the origin's ACM certificate is created."
  type        = string
  default     = "us-east-1"
}

variable "cloudflare_zone_id" {
  description = "The parent zone's (russetleaf.dev) Cloudflare zone ID, which receives the NS and DS records."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_zone_id))
    error_message = "cloudflare_zone_id must be the zone's 32-character hexadecimal ID."
  }
}

variable "web_acl_arn" {
  description = "The edge web ACL's ARN (module waf-web-acl, scope CLOUDFRONT), associated with the distribution and attached to the pricing plan."
  type        = string
}

variable "pricing_plan_tier" {
  description = "The CloudFront flat-rate pricing plan's tier: FREE for aws.russetleaf.dev."
  type        = string
  default     = "FREE"

  validation {
    condition     = contains(["FREE", "PRO", "BUSINESS", "PREMIUM"], var.pricing_plan_tier)
    error_message = "pricing_plan_tier must be FREE, PRO, BUSINESS or PREMIUM."
  }
}

variable "media_bucket" {
  description = "The media bucket (module s3-bucket) that serves /wp-content/uploads/* through origin access control."
  type = object({
    name                 = string
    arn                  = string
    regional_domain_name = string
  })
}

variable "offline_bucket" {
  description = "The offline-page bucket (module s3-bucket) that serves /offline/* and the 503 error page through origin access control."
  type = object({
    name                 = string
    arn                  = string
    regional_domain_name = string
  })
}

variable "offline_page_path" {
  description = "The page CloudFront returns, with status 503, when the origin answers 502, 503 or 504 or cannot be reached."
  type        = string
  default     = "/offline/index.html"
}

variable "origin_connection_timeout" {
  description = "Seconds CloudFront waits to connect to the origin before it gives up (and serves the offline page): 2 (Phase 3 step 1.2)."
  type        = number
  default     = 2
}

variable "origin_connection_attempts" {
  description = "How many times CloudFront tries to connect to the origin: 1 (Phase 3 step 1.2)."
  type        = number
  default     = 1
}

variable "error_caching_seconds" {
  description = "How long CloudFront caches an error response from the origin: 10 seconds (Phase 3 step 1.2)."
  type        = number
  default     = 10
}

# The key-signing key's name: spec 1.2 decision 2, decided A (2026-12-29):
# rl_<scope>_ksk (rl_aws_ksk), and rl_<scope>_ksk_<YYYYMMDD> for a second key
# during a rotation. Underscores, because Route 53 refuses hyphens: "Name can
# include numbers, letters, and underscores (_)" (CreateKeySigningKey); the
# naming standard's "Systems that refuse hyphens" (russetleaf-docs #551).
variable "ksk_name" {
  description = "The Route 53 key-signing key's name, rl_<scope>_ksk (rl_aws_ksk), or rl_<scope>_ksk_<YYYYMMDD> for a second key during a rotation (spec 1.2 decision 2, decided A). Underscores, because Route 53 refuses hyphens: letters, digits and underscores only."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_]{3,128}$", var.ksk_name))
    error_message = "ksk_name must be 3 to 128 letters, digits or underscores."
  }
}

variable "key_administrator_arns" {
  description = "The key custodians, who administer the DNSSEC and RDS keys but never use them: IAM roles or users, never the account root. Required, with no default, so the root module names them."
  type        = list(string)

  validation {
    condition = length(var.key_administrator_arns) > 0 && alltrue([
      for a in var.key_administrator_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:(role|user)/", a)) && !endswith(a, ":root")
    ])
    error_message = "key_administrator_arns must name at least one IAM role or user ARN, and never the account root (:root)."
  }
}
