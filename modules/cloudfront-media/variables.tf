variable "name" {
  description = "The distribution's comment and the origin access control's name, rl-<scope>-<purpose> (naming standard: CloudFront distribution and origin access control), such as rl-onprem-media; also the certificate's Name tag (pending the naming standard's row for ACM certificates, step 5.2 spec)."
  type        = string

  validation {
    condition     = can(regex("^rl-[a-z0-9]+(-[a-z0-9]+)+$", var.name)) && length(var.name) <= 63
    error_message = "name must be rl-<scope>-<purpose> in lower case, at most 63 characters."
  }
}

variable "domain_name" {
  description = "The hostname the distribution serves, such as media.russetleaf.dev: the certificate's name, the distribution's alias and the Cloudflare record's name."
  type        = string
}

variable "cloudflare_zone_id" {
  description = "The Cloudflare zone that holds domain_name, where the certificate's validation record and the DNS-only CNAME are written."
  type        = string
}

variable "bucket" {
  description = "The private bucket the distribution reads through origin access control: its name, ARN and Region-specific domain name (module s3-bucket's outputs)."
  type = object({
    name                 = string
    arn                  = string
    regional_domain_name = string
  })
}

variable "read_prefix" {
  description = "The only key prefix the distribution may read, without slashes at either end (uploads for WordPress's S3-Uploads); any other key answers 403."
  type        = string

  validation {
    condition     = length(var.read_prefix) > 0 && !startswith(var.read_prefix, "/") && !endswith(var.read_prefix, "/")
    error_message = "read_prefix must be a non-empty prefix with no leading or trailing slash."
  }
}

variable "web_acl_arn" {
  description = "The AWS WAF web ACL (scope CLOUDFRONT) attached to the distribution, which a flat-rate pricing plan requires (module waf-web-acl)."
  type        = string
}

variable "security_headers" {
  description = "Whether AWS's managed SecurityHeadersPolicy adds HSTS, X-Content-Type-Options, X-Frame-Options, Referrer-Policy and X-XSS-Protection to every response; the Free plan allows AWS's managed response headers policies. On by default, pending the operator (step 5.2 spec, decision 15, proposed in russetleaf-docs pull request 527, pending)."
  type        = bool
  default     = true
}
