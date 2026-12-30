variable "chart_version" {
  description = "The argo-cd chart's version: the one envs/onprem pins (argocd_chart_version) and russetleaf-gitops's bootstrap/onprem/argocd.yaml names, so both sites run the same Argo CD. Moved by hand with envs/onprem's pin until Renovate tracks both (russetleaf-docs Phase 1 improvements list, row I1-196)."
  type        = string
  default     = "10.20.12"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.chart_version))
    error_message = "The chart version is an exact version, such as 10.20.12."
  }
}

variable "values" {
  description = "The chart's value files, in order: russetleaf-gitops's platform/argocd/overlays/onprem/values.yaml, then platform/argocd/overlays/aws/values.yaml, read by the root module at a pinned commit, as envs/onprem reads its values."
  type        = list(string)

  validation {
    condition     = length(var.values) > 0
    error_message = "At least the on-premises values file is needed."
  }
}

variable "slack_token_secret_name" {
  description = "The Secrets Manager entry that holds Slack russetleaf-bot's token for Argo CD Notifications, as a plain string (Phase 3 step 1.7). The name is the step 1.8 spec's (Approach 3); the spec's two pending decisions, decision 1 (TLS for Argo CD's server on AWS) and decision 2 (Renovate for the argo-cd chart pins), do not change it."
  type        = string
  default     = "rl/aws/argocd/slack-bot-token"
}

variable "slack_token_revision" {
  description = "The revision of the token written to argocd-notifications-secret. The token is write-only, so OpenTofu cannot see a new value in Secrets Manager: raise this number to write it again into a running cluster. Each demo-up creates the Secret afresh, whatever the number."
  type        = number
  default     = 1
}

variable "gitops_repo_url" {
  description = "The repository the root Application syncs."
  type        = string
  default     = "https://github.com/russetleaf/russetleaf-gitops.git"
}

variable "gitops_revision" {
  description = "The branch, tag or commit of gitops_repo_url the root Application syncs."
  type        = string
  default     = "main"
}

variable "gitops_path" {
  description = "The folder of gitops_repo_url the root Application syncs."
  type        = string
  default     = "bootstrap/aws"
}
