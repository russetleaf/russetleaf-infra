# The app-permissions module's names, trust and policies, checked on a plan with a
# mocked AWS provider, so the test needs no credentials (Phase 3 plan step 1.7)

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  # A mocked policy document would be a random string, which IAM refuses as JSON;
  # the statements are checked on the data sources' arguments instead
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }
}

variables {
  cluster_name            = "rl-use1"
  organization_id         = "o-exampleorg1"
  media_bucket_arn        = "arn:aws:s3:::rl-aws-media-abcd1234"
  onprem_media_bucket_arn = "arn:aws:s3:::rl-onprem-media-efgh5678"
  proxy_resource_id       = "prx-0123456789abcdef0"
  secrets_kms_key_arn     = "arn:aws:kms:us-east-1:111111111111:key/11111111-1111-1111-1111-111111111111"
}

run "names" {
  command = plan

  assert {
    condition     = aws_iam_role.this["wordpress"].name == "rl-aws-wordpress-app" && aws_iam_role.this["seed_job"].name == "rl-aws-seed-job-copy"
    error_message = "The roles follow the step 1.7 spec's names."
  }

  assert {
    condition     = toset([for secret in aws_secretsmanager_secret.app : secret.name]) == toset(["rl/aws/wordpress/google-oauth-client", "rl/aws/argocd/slack-bot-token"])
    error_message = "The secrets are rl/aws/<namespace>/<name>."
  }

  assert {
    condition     = alltrue([for secret in aws_secretsmanager_secret.app : secret.recovery_window_in_days == 0])
    error_message = "The demo stack's secrets are deleted at once, so the next demo-up can create them."
  }

  assert {
    condition     = alltrue([for secret in aws_secretsmanager_secret.app : secret.kms_key_id == var.secrets_kms_key_arn])
    error_message = "The hand-set secrets are encrypted with the demo stack's secrets key alias/rl-aws-secrets (step 1.6 decision 7: B)."
  }
}

run "trust" {
  command = plan

  assert {
    condition     = one(data.aws_iam_policy_document.pod_identity_trust.statement).principals != null && one(one(data.aws_iam_policy_document.pod_identity_trust.statement).principals).identifiers == toset(["pods.eks.amazonaws.com"])
    error_message = "The roles trust EKS Pod Identity only."
  }

  assert {
    condition     = one(one(data.aws_iam_policy_document.pod_identity_trust.statement).condition).variable == "aws:SourceOrgId" && one(one(data.aws_iam_policy_document.pod_identity_trust.statement).condition).values == tolist(["o-exampleorg1"])
    error_message = "aws:SourceOrgId guards against the confused deputy (step 0.2 decision 2, A)."
  }
}

run "associations" {
  command = plan

  assert {
    condition     = aws_eks_pod_identity_association.this["wordpress"].namespace == "wordpress" && aws_eks_pod_identity_association.this["wordpress"].service_account == "wordpress" && aws_eks_pod_identity_association.this["seed_job"].service_account == "seed-job"
    error_message = "One association per service account."
  }
}

run "wordpress_policy" {
  command = plan

  assert {
    condition     = toset([for s in data.aws_iam_policy_document.wordpress.statement : s.sid]) == toset(["ListMedia", "ReadWriteMedia", "ConnectThroughProxy"])
    error_message = "WordPress gets the media bucket and the proxy, and no key without one."
  }

  assert {
    condition     = one([for s in data.aws_iam_policy_document.wordpress.statement : s.resources if s.sid == "ConnectThroughProxy"]) == toset(["arn:aws:rds-db:us-east-1:111111111111:dbuser:prx-0123456789abcdef0/wordpress"])
    error_message = "rds-db:connect names the proxy's wordpress user only."
  }

  assert {
    condition     = one([for s in data.aws_iam_policy_document.wordpress.statement : s.resources if s.sid == "ReadWriteMedia"]) == toset(["arn:aws:s3:::rl-aws-media-abcd1234/*"])
    error_message = "WordPress writes only the aws.russetleaf.dev media bucket."
  }
}

run "seed_job_policy" {
  command = plan

  assert {
    condition     = one([for s in data.aws_iam_policy_document.seed_job.statement : s.actions if s.sid == "ReadOnpremMedia"]) == toset(["s3:GetObject"]) && one([for s in data.aws_iam_policy_document.seed_job.statement : s.resources if s.sid == "ReadOnpremMedia"]) == toset(["arn:aws:s3:::rl-onprem-media-efgh5678/*"])
    error_message = "The seed Job only reads russetleaf.dev's media."
  }

  assert {
    condition     = one([for s in data.aws_iam_policy_document.seed_job.statement : s.actions if s.sid == "WriteMedia"]) == toset(["s3:PutObject"])
    error_message = "The seed Job writes aws.russetleaf.dev's media and never deletes."
  }

  assert {
    condition     = alltrue([for s in data.aws_iam_policy_document.seed_job.statement : !contains(tolist(s.actions), "s3:DeleteObject")])
    error_message = "The seed Job never deletes."
  }
}

run "spike_fallback_drops_database_permission" {
  command = plan

  variables {
    proxy_resource_id = null
  }

  assert {
    condition     = !contains([for s in data.aws_iam_policy_document.wordpress.statement : s.sid], "ConnectThroughProxy") && !contains([for s in data.aws_iam_policy_document.seed_job.statement : s.sid], "ConnectThroughProxy")
    error_message = "Without the proxy's IAM path, neither role gets rds-db:connect."
  }
}

run "media_key_when_sse_kms" {
  command = plan

  variables {
    media_bucket_kms_key_arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  }

  assert {
    condition     = one([for s in data.aws_iam_policy_document.wordpress.statement : one(s.condition).values if s.sid == "MediaKey"]) == tolist(["s3.us-east-1.amazonaws.com"])
    error_message = "The key is used only through S3."
  }
}

run "input_checks" {
  command = plan

  variables {
    onprem_media_bucket_arn = "arn:aws:s3:::rl-onprem-db-backups-efgh5678"
    proxy_resource_id       = "db-ABCDEF"
  }

  expect_failures = [var.onprem_media_bucket_arn, var.proxy_resource_id]
}

run "secrets_key_required" {
  command = plan

  variables {
    secrets_kms_key_arn = null
  }

  expect_failures = [var.secrets_kms_key_arn]
}
