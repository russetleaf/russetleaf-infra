# The origin secret: the X-Origin-Verify header's value, which CloudFront sends to the
# ALB and the ALB's listener rule requires (Phase 3 step 1.2). OpenTofu generates it, so
# it is in the encrypted state (ADR 1054), as CloudFront's origin configuration needs
# it; envs/aws reads it from Secrets Manager for the listener rule. The entry has
# prevent_destroy.

resource "random_password" "origin_verify" {
  length  = 48
  special = false
}

resource "aws_secretsmanager_secret" "origin_verify" {
  # checkov:skip=CKV_AWS_149:PENDING the operator, the step 1.6 spec's pending decision on the origin secret's key (A, aws/secretsmanager, as built; B, alias/rl-aws-secrets): encrypted with KMS (ADR 1050) by the AWS managed key aws/secretsmanager, as envs/onprem's entries; reads are limited by IAM
  # checkov:skip=CKV2_AWS_57:Rotated by replacing random_password and applying envs/aws-edge then envs/aws, since CloudFront and the ALB rule must change together, which a rotation Lambda cannot do
  name        = "rl/${var.scope}/edge/origin-verify"
  description = "The ${local.origin_verify_header} header value CloudFront sends to the ALB origin"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "origin_verify" {
  secret_id     = aws_secretsmanager_secret.origin_verify.id
  secret_string = random_password.origin_verify.result
}
