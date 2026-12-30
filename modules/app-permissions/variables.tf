# The app-permissions module's inputs (Phase 3 step 1.7 spec).

variable "site" {
  description = "The site code that the roles' and secrets' names take (naming standard: roles `rl-<scope>-<who uses it>-<purpose>`, a cluster's secrets `rl/<site>/<namespace>/<name>`)."
  type        = string
  default     = "aws"
}

variable "secrets" {
  description = "The Secrets Manager entries for aws.russetleaf.dev, by namespace and name, each with its description. Their values are set by hand after the apply (the step 1.7 setup guide); OpenTofu writes none. The SES credential of decision 1 is not here."
  type = map(object({
    namespace   = string
    description = string
  }))
  default = {
    "wordpress/google-oauth-client" = {
      namespace   = "wordpress"
      description = "The Google OAuth client of aws.russetleaf.dev's sign-in, separate from russetleaf.dev's (set by hand)"
    }
    "argocd/slack-bot-token" = {
      namespace   = "argocd"
      description = "Slack russetleaf-bot's token for Argo CD Notifications on aws.russetleaf.dev, an entry separate from russetleaf.dev's (set by hand)"
    }
  }

  validation {
    condition     = alltrue([for key, secret in var.secrets : startswith(key, "${secret.namespace}/") && can(regex("^[a-z0-9-]+/[a-z0-9-]+$", key))])
    error_message = "Each key is <namespace>/<name> in lower-case letters, digits and hyphens, and starts with its own namespace."
  }
}

# Step 1.6 spec decision 7 (decided 2026-12-29: B): every secret of the demo stack is
# under alias/rl-aws-secrets, step 1.7's included
variable "secrets_kms_key_arn" {
  description = "The ARN of the customer-managed key `alias/rl-aws-secrets` from `envs/aws-edge`, for the hand-set secrets; its policy lets only External Secrets' role (`rl-aws-external-secrets-read`) and the other named readers decrypt, through Secrets Manager (step 1.6 spec decision 7, decided 2026-12-29: B)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:", var.secrets_kms_key_arn))
    error_message = "secrets_kms_key_arn is a KMS key ARN: alias/rl-aws-secrets (step 1.6 decision 7), never null, which would fall back to aws/secretsmanager."
  }
}

variable "secret_recovery_window_days" {
  description = "PENDING step 1.7 decision 4. The days a deleted secret can be restored. 0 deletes at once, so the next demo-up can create the same name again; a hand-set value is then lost with every demo-down."
  type        = number
  default     = 0
}

variable "cluster_name" {
  description = "The EKS cluster that the Pod Identity associations belong to (`modules/eks-cluster`, step 1.4)."
  type        = string
}

variable "organization_id" {
  description = "The Organization's ID, for the roles' `aws:SourceOrgId` condition against the confused deputy (step 0.2 decision 2, A). Supplied from outside the repo."
  type        = string
}

variable "media_bucket_arn" {
  description = "The ARN of the aws.russetleaf.dev media bucket, `rl-aws-media-<suffix>` (`envs/aws-edge`, step 1.2)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::rl-[a-z0-9-]+$", var.media_bucket_arn))
    error_message = "media_bucket_arn is an S3 bucket ARN named rl-..."
  }
}

variable "media_bucket_kms_key_arn" {
  description = "The media bucket's customer-managed key, if it uses SSE-KMS; null for SSE-S3, which needs no key permission."
  type        = string
  default     = null
}

variable "onprem_media_bucket_arn" {
  description = "The ARN of russetleaf.dev's media bucket, `rl-onprem-media-<suffix>` in russetleaf-onprem (SSE-S3, no key policy), which the seed Job reads. The bucket policy statement that lets this account read it is added in `envs/onprem`."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::rl-onprem-media-[a-z0-9]+$", var.onprem_media_bucket_arn))
    error_message = "onprem_media_bucket_arn is the ARN of rl-onprem-media-<suffix>."
  }
}

variable "proxy_resource_id" {
  description = "The RDS Proxy's resource ID (prx-..., `modules/rds-mariadb` output `proxy_resource_id`), for `rds-db:connect` as `db_username`. Null leaves the database permission out, as on the spike's fallback (Phase 3 plan step 1.6, **Fail**), where External Secrets syncs the password instead."
  type        = string
  default     = null

  validation {
    condition     = var.proxy_resource_id == null || can(regex("^prx-[a-z0-9]+$", var.proxy_resource_id))
    error_message = "proxy_resource_id is prx-... or null."
  }
}

variable "db_username" {
  description = "The database user that WordPress and the seed Job log in to the proxy as."
  type        = string
  default     = "wordpress"
}

variable "db_setup_secret_arns" {
  description = "The secrets the db-setup Job reads (`modules/rds-mariadb`): `master_user_secret_arn`, and `app_secret_arn` on the spike's fallback (step 1.6 decision 2), all under `secrets_kms_key_arn`."
  type        = list(string)

  validation {
    condition     = length(var.db_setup_secret_arns) > 0 && alltrue([for arn in var.db_setup_secret_arns : can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[A-Za-z0-9/_+=.@!-]+$", arn))])
    error_message = "db_setup_secret_arns is one or more Secrets Manager secret ARNs, never a wildcard."
  }
}

variable "service_accounts" {
  description = "The namespace and service account of each workload, as `russetleaf-gitops` names them (steps 3.1 and 3.2)."
  type = object({
    wordpress = optional(object({ namespace = string, name = string }), { namespace = "wordpress", name = "wordpress" })
    seed_job  = optional(object({ namespace = string, name = string }), { namespace = "wordpress", name = "seed-job" })
    # Pending the operator (I1-205): the db-setup role's service account, step 1.7
    # spec decision 1 of 2 on the db-setup role (russetleaf-docs #776); option A as built
    db_setup = optional(object({ namespace = string, name = string }), { namespace = "wordpress", name = "db-setup" })
  })
  default = {}
}

variable "tags" {
  description = "Tags added to every resource that takes them, beyond the provider's default tags."
  type        = map(string)
  default     = {}
}
