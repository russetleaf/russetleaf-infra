variable "state_passphrase" {
  description = "The passphrase for the state and plan encryption (Bitwarden: OpenTofu russetleaf - state passphrase)."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "aws_account_id" {
  description = "The russetleaf-aws account's ID, passed as TF_VAR_aws_account_id from aws sts get-caller-identity at plan time, never committed."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id is a 12-digit AWS account ID."
  }
}

variable "aws_profile" {
  description = "The AWS CLI profile for russetleaf-aws (the naming standard's admin profile)."
  type        = string
  default     = "rl-aws-admin"
}

variable "cluster_name" {
  description = "The EKS cluster the test pods run in, with the EKS Pod Identity agent: rl-use1, the Bottlerocket spike's cluster or the demo stack's (step 1.4)."
  type        = string
  default     = "rl-use1"
}

variable "vpc_id" {
  description = "The cluster's VPC, where the instance and the proxy go."
  type        = string

  validation {
    condition     = can(regex("^vpc-[0-9a-f]+$", var.vpc_id))
    error_message = "vpc_id is a VPC ID, vpc-<hex>."
  }
}

variable "private_subnet_ids" {
  description = "Two of the cluster VPC's private subnets, in two Availability Zones, neither in use1-az3, where RDS Proxy does not run (the plan checks)."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) == 2 && length(distinct(var.private_subnet_ids)) == 2
    error_message = "Give exactly two private subnets: RDS and RDS Proxy need two Availability Zones."
  }
}

variable "cluster_security_group_id" {
  description = "The EKS cluster security group, which the pods' network interfaces use with the VPC CNI (aws eks describe-cluster --query cluster.resourcesVpcConfig.clusterSecurityGroupId)."
  type        = string

  validation {
    condition     = can(regex("^sg-[0-9a-f]+$", var.cluster_security_group_id))
    error_message = "cluster_security_group_id is a security group ID, sg-<hex>."
  }
}

variable "rds_kms_key_arn" {
  description = "The RDS key alias/rl-aws-rds from envs/aws-edge (its output rds_kms_key_arn), as the demo stack uses."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:us-east-1:[0-9]{12}:key/", var.rds_kms_key_arn))
    error_message = "rds_kms_key_arn is a KMS key ARN in us-east-1."
  }
}

variable "secrets_kms_key_arn" {
  description = "The secrets key alias/rl-aws-secrets from envs/aws-edge (its output secrets_kms_key_arn), for the master user's secret, as the demo stack uses (step 1.6 decision 7, B)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:us-east-1:[0-9]{12}:key/", var.secrets_kms_key_arn))
    error_message = "secrets_kms_key_arn is a KMS key ARN in us-east-1."
  }
}
