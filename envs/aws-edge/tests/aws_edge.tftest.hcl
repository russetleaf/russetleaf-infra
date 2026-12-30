# The root module's wiring, checked on a plan with mocked AWS, Cloudflare and random
# providers, so the test needs no credentials, no state and no passphrase from
# Bitwarden (Phase 3 step 1.2 spec). The modules' own settings are checked by their
# tests; this checks what the root adds: the buckets and their lifecycles, the offline
# page, the backup key, the web ACL's five rules and the edge's inputs. The IDs and
# ARNs below are made up.

mock_provider "aws" {
  # Mocked policy documents and ARNs would be random strings, which the resources that
  # take them refuse; any valid value serves
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_resource "aws_route53_zone" {
    defaults = {
      arn          = "arn:aws:route53:::hostedzone/Z0000000000000000000"
      name_servers = ["ns-1.awsdns-00.com", "ns-2.awsdns-00.net", "ns-3.awsdns-00.org", "ns-4.awsdns-00.co.uk"]
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:111111111111:certificate/00000000-0000-0000-0000-000000000000"
      domain_validation_options = [{
        domain_name           = "aws.russetleaf.dev"
        resource_record_name  = "_0000.aws.russetleaf.dev."
        resource_record_type  = "CNAME"
        resource_record_value = "_0000.acm-validations.aws."
      }]
    }
  }

  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn = "arn:aws:cloudfront::111111111111:distribution/E000000000000"
    }
  }

  mock_resource "aws_wafv2_web_acl" {
    defaults = {
      arn = "arn:aws:wafv2:us-east-1:111111111111:global/webacl/rl-aws-edge/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_sesv2_email_identity" {
    defaults = {
      dkim_signing_attributes = {
        tokens = ["token1", "token2", "token3"]
      }
    }
  }
}

mock_provider "cloudflare" {}

mock_provider "random" {}

# A known suffix, so the bucket names can be checked
override_resource {
  target = random_string.bucket_suffix
  values = {
    result = "abcd1234"
  }
}

variables {
  state_passphrase       = "0000000000000000000000000000000000000000000000000000000000000000"
  aws_account_id         = "111111111111"
  cloudflare_zone_id     = "0123456789abcdef0123456789abcdef"
  key_administrator_arns = ["arn:aws:iam::111111111111:role/rl-aws-key-custodian"]
}

run "bucket_names" {
  command = plan

  assert {
    condition = output.bucket_names == {
      offline    = "rl-aws-offline-abcd1234"
      media      = "rl-aws-media-abcd1234"
      loki       = "rl-aws-loki-abcd1234"
      tempo      = "rl-aws-tempo-abcd1234"
      db_backups = "rl-aws-db-backups-abcd1234"
    }
    error_message = "The five buckets must be named rl-aws-<purpose>-<suffix> (spec 1.2, Names)."
  }
}

run "bucket_lifecycles" {
  command = plan

  assert {
    condition     = local.buckets.media.versioned && local.buckets.media.noncurrent_expiration_days == 90 && local.buckets.media.expiration_days == null
    error_message = "The media bucket must be versioned, keeping old versions 90 days and current ones for ever (ADR 1042)."
  }

  assert {
    condition     = local.buckets.loki.expiration_days == null && local.buckets.tempo.expiration_days == 7
    error_message = "By default Loki's bucket has no expiry (step 1.2 decision 9's recommendation, A, pending) and Tempo's expires objects after 7 days (plan step 1.2)."
  }

  assert {
    condition     = local.buckets.db_backups.versioned && local.buckets.db_backups.expiration_days == 30 && local.buckets.db_backups.noncurrent_expiration_days == 30
    error_message = "The backup bucket must be versioned (for step 2.5's replication) and keep dumps 30 days, as the disaster recovery plan sets."
  }

  assert {
    condition     = !local.buckets.offline.versioned && local.buckets.offline.expiration_days == null
    error_message = "The offline-page bucket keeps its one page, unversioned, since OpenTofu holds its source."
  }
}

# Step 1.2 decision 9 is pending: option B, the plan's 14 days, must still be possible
run "loki_expiry_option_b" {
  command = plan

  variables {
    loki_expiration_days = 14
  }

  assert {
    condition     = local.buckets.loki.expiration_days == 14
    error_message = "loki_expiration_days must set the Loki bucket's expiry."
  }
}

run "loki_expiry_shorter_than_retention_refused" {
  command = plan

  variables {
    loki_expiration_days = 7
  }

  expect_failures = [var.loki_expiration_days]
}

run "offline_page" {
  command = plan

  assert {
    condition     = aws_s3_object.offline_page.key == "offline/index.html" && aws_s3_object.offline_page.content_type == "text/html; charset=utf-8"
    error_message = "The offline page must be offline/index.html, served as HTML, at the path the distribution's error responses name."
  }

  assert {
    condition     = strcontains(aws_s3_object.offline_page.content, "The AWS demo is offline. Visit russetleaf.dev.") && strcontains(aws_s3_object.offline_page.content, "href=\"https://russetleaf.dev\"")
    error_message = "The offline page must carry the plan's text and link to https://russetleaf.dev."
  }

  assert {
    condition     = !strcontains(aws_s3_object.offline_page.content, "src=") && !strcontains(aws_s3_object.offline_page.content, "<link")
    error_message = "The offline page must load no external assets (spec 1.2, The offline page)."
  }
}

run "edge_wiring" {
  command = plan

  assert {
    condition     = module.edge_web_acl.rule_count == 5
    error_message = "The edge web ACL must hold exactly five rules, the Free plan's limit (ADR 3009)."
  }

  assert {
    condition     = output.zone_id != null && output.cloudfront_certificate_arn != null && output.origin_certificate_arn != null
    error_message = "The outputs for envs/aws must include the zone and both certificates."
  }
}

# The operator's answers to the step 1.2 spec's decisions 2 and 3 (2026-12-29), which
# this root passes to the modules; the modules' own tests check that each input
# reaches its resource
run "edge_decisions" {
  command = plan

  assert {
    condition     = local.edge_ksk_name == "rl_aws_ksk"
    error_message = "The key-signing key is rl_aws_ksk (spec 1.2 decision 2, A)."
  }

  assert {
    condition     = local.edge_managed_rule_count_overrides == { core_rule_set = ["SizeRestrictions_BODY"] }
    error_message = "The edge web ACL counts the core rule set's SizeRestrictions_BODY and nothing else (spec 1.2 decision 3, A)."
  }
}

run "backup_key_without_users" {
  command = plan

  assert {
    condition     = aws_kms_alias.db_backups.name == "alias/rl-aws-db-backups" && aws_kms_key.db_backups.enable_key_rotation
    error_message = "The backup key must be alias/rl-aws-db-backups, with rotation on (ADR 1043)."
  }

  assert {
    condition     = local.db_backups_key_statements == ["CustodiansAdminister"]
    error_message = "With no backup or restore role named yet, the backup key's policy must hold only the custodians' administration."
  }
}

run "backup_key_with_users" {
  command = plan

  variables {
    db_backup_writer_arns = ["arn:aws:iam::111111111111:role/rl-aws-db-backup"]
    db_backup_reader_arns = ["arn:aws:iam::111111111111:role/rl-aws-db-restore"]
  }

  assert {
    condition     = local.db_backups_key_statements == ["CustodiansAdminister", "BackupWrites", "RestoreReads"]
    error_message = "Named backup and restore roles must each get their own statement, through S3 only."
  }
}

run "account_root_refused_as_backup_user" {
  command = plan

  variables {
    db_backup_writer_arns = ["arn:aws:iam::111111111111:root"]
  }

  expect_failures = [var.db_backup_writer_arns]
}

run "secrets_key" {
  command = plan

  assert {
    condition     = aws_kms_alias.secrets.name == "alias/rl-aws-secrets" && aws_kms_key.secrets.enable_key_rotation && aws_kms_key.secrets.deletion_window_in_days == 30
    error_message = "The demo stack's secrets key must be alias/rl-aws-secrets, with yearly rotation (step 1.6 decision 7: B)."
  }

  assert {
    condition = local.secrets_key_reader_arns == [
      "arn:aws:iam::111111111111:role/rl-aws-external-secrets-read",
      "arn:aws:iam::111111111111:role/rl-aws-rds-proxy-wordpress",
      "arn:aws:iam::111111111111:role/rl-aws-db-setup-secrets",
    ]
    error_message = "Only External Secrets, the proxy and db-setup may decrypt the demo stack's secrets (step 1.6 decision 7: B)."
  }

  assert {
    condition     = local.secrets_key_writer_arns == ["arn:aws:iam::111111111111:role/rl-aws-github-demo-apply"]
    error_message = "By default only the demo apply role writes the demo stack's secrets."
  }

  assert {
    condition     = local.secrets_key_statements == ["CustodiansAdminister", "WritersThroughSecretsManager", "WritersGrantToRDS", "ReadersThroughSecretsManager"]
    error_message = "The secrets key's policy must hold the custodians' administration, the writers' use and grants, and the readers' decryption, and nothing else."
  }

  assert {
    condition     = output.secrets_kms_key_arn != null
    error_message = "envs/aws needs the secrets key's ARN for the secrets and master_user_secret_kms_key_id."
  }
}

run "secrets_key_extra_writer" {
  command = plan

  variables {
    secrets_key_extra_writer_arns = ["arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_AdministratorAccess_0123456789abcdef"]
  }

  assert {
    condition     = length(local.secrets_key_writer_arns) == 2 && contains(local.secrets_key_writer_arns, "arn:aws:iam::111111111111:role/rl-aws-github-demo-apply")
    error_message = "An extra writer is added to the demo apply role, never in its place."
  }
}

run "account_root_refused_as_secrets_writer" {
  command = plan

  variables {
    secrets_key_extra_writer_arns = ["arn:aws:iam::111111111111:root"]
  }

  expect_failures = [var.secrets_key_extra_writer_arns]
}

run "secrets_reader_names_checked" {
  command = plan

  variables {
    secrets_key_reader_role_names = ["Not A Role"]
  }

  expect_failures = [var.secrets_key_reader_role_names]
}

run "account_id_checked" {
  command = plan

  variables {
    aws_account_id = "not-an-id"
  }

  expect_failures = [var.aws_account_id]
}
