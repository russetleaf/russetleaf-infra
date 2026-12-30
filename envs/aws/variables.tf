variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054): the Bitwarden item \"OpenTofu russetleaf - state passphrase\", passed as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "aws_account_id" {
  description = "russetleaf-aws's account ID; kept out of Git, in aws.auto.tfvars (aws.auto.tfvars.example), or in CI's variables."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "An AWS account ID is 12 digits."
  }
}

variable "log_archive_bucket_arn" {
  description = "The Log Archive bucket that receives the flow logs and Resolver query logs: envs/security's output network_logs_bucket_arn (arn:aws:s3:::rl-org-network-logs-<suffix>)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::rl-org-network-logs-[a-z0-9]{8}$", var.log_archive_bucket_arn))
    error_message = "log_archive_bucket_arn is envs/security's network_logs_bucket_arn, arn:aws:s3:::rl-org-network-logs-<suffix>."
  }
}

variable "dns_firewall_managed_threat_list_ids" {
  description = "The IDs of AWS's managed domain lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl in us-east-1, keyed by those names (aws route53resolver list-firewall-domain-lists); the module checks each ID against its name (step 1.3 decision 5, C)."
  type        = map(string)
}

variable "dns_firewall_mode" {
  description = "What DNS Firewall does with a lookup outside the allow-list: ALERT for the first demo, while the Resolver query logs show whether dns-allowed-domains.txt is complete, then BLOCK (plan step 1.3). The switch is a pull request that changes this default. The managed malware and botnet list rules take this mode too, as built; whether they block from the first demo instead is pending the operator (the step 1.3 spec's pending decision 1 of 10, on the managed-list rules in the first demo, built as its option B)."
  type        = string
  default     = "ALERT"

  validation {
    condition     = contains(["ALERT", "BLOCK"], var.dns_firewall_mode)
    error_message = "The DNS Firewall mode is ALERT or BLOCK."
  }
}

# Phase 3 step 1.6 spec, decision 2 (decided 2026-12-29: A): the spike
# (spikes/rds-iam) tests end-to-end IAM from RDS Proxy to MariaDB. No default until
# its result is known; the pull request that records the result gives this its
# default, IAM_AUTH on a pass or SECRETS on a fail
variable "rds_proxy_auth_scheme" {
  description = "How RDS Proxy logs in to the database: IAM_AUTH (end-to-end IAM, no wordpress secret) if the step 1.6 spike passes, SECRETS (the wordpress secret, the plan's fallback) if it fails. Clients log in to the proxy with IAM tokens over TLS either way."
  type        = string

  validation {
    condition     = contains(["IAM_AUTH", "SECRETS"], var.rds_proxy_auth_scheme)
    error_message = "rds_proxy_auth_scheme is IAM_AUTH or SECRETS (step 1.6 decision 2)."
  }
}
