# The RDS IAM spike's settings, checked on a plan with a mocked AWS provider, so the
# test needs no credentials and creates nothing (Phase 3 step 1.6 spec, approach 1).
# The rds-mariadb module's own settings are checked by its test; this checks what the
# spike sets: a single-AZ instance on the smallest class, end-to-end IAM through the
# proxy, no restore, the test roles' permissions and the subnets' zones. The IDs and
# ARNs below are made up.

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

  # A mocked policy document would be a random string, which IAM refuses as JSON
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_resourcegroupstaggingapi_resources" {
    defaults = {
      resource_tag_mapping_list = []
    }
  }

  mock_data "aws_subnet" {
    defaults = {
      vpc_id               = "vpc-0123456789abcdef0"
      availability_zone_id = "use1-az1"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }

  mock_resource "aws_db_proxy" {
    defaults = {
      arn = "arn:aws:rds:us-east-1:111111111111:db-proxy:prx-0123456789abcdef0"
    }
  }

  mock_resource "aws_db_proxy_default_target_group" {
    defaults = {
      name = "default"
    }
  }

  mock_resource "aws_db_instance" {
    defaults = {
      resource_id        = "db-ABCDEFGHIJKLMNOPQRSTUVWXYZ"
      master_user_secret = [{ kms_key_id = "", secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds-mocked", secret_status = "active" }]
    }
  }
}

variables {
  state_passphrase          = "0123456789012345678901234567890123456789012345678901234567890123"
  aws_account_id            = "111111111111"
  vpc_id                    = "vpc-0123456789abcdef0"
  private_subnet_ids        = ["subnet-aaaa", "subnet-bbbb"]
  cluster_security_group_id = "sg-0123456789abcdef0"
  rds_kms_key_arn           = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  secrets_kms_key_arn       = "arn:aws:kms:us-east-1:111111111111:key/11111111-1111-1111-1111-111111111111"
}

run "instance" {
  command = plan

  assert {
    condition     = module.db.instance_identifier == "rl-aws-wordpress-test" && module.db.final_snapshot_prefix == "rl-aws-wordpress-test-final"
    error_message = "The spike's names end -test (naming standard, resources created for a test), so its final snapshot never matches the demo stack's rl-aws-wordpress-final-*."
  }

  assert {
    condition     = local.instance_class == "db.t4g.micro" && !local.multi_az
    error_message = "A single-AZ instance on the smallest class (approach 1)."
  }

  assert {
    condition     = module.db.restored_from_snapshot == null
    error_message = "The spike never restores a snapshot."
  }

  assert {
    condition     = local.proxy_auth_scheme == "IAM_AUTH" && module.db.app_secret_arn == null
    error_message = "End-to-end IAM (decision 2, A): default_auth_scheme IAM_AUTH and no wordpress secret."
  }

  assert {
    condition     = startswith(local.engine_version, "11.4.") && tonumber(split(".", local.engine_version)[2]) >= 10
    error_message = "The engine the demo stack uses, 11.4.10 or later (decision 3)."
  }
}

run "test_roles" {
  command = plan

  assert {
    condition     = aws_iam_role.rds_iam_test.name == "rl-aws-rds-iam-test" && aws_iam_role.db_setup.name == "rl-aws-db-setup-secrets"
    error_message = "The test pod's role is rl-aws-rds-iam-test; the setup pod's is rl-aws-db-setup-secrets, the name the secrets key's policy lets decrypt."
  }

  assert {
    condition     = local.rds_iam_test_dbuser_arn == "arn:aws:rds-db:us-east-1:111111111111:dbuser:prx-0123456789abcdef0/wordpress"
    error_message = "The test pod may connect only as wordpress, only through the proxy."
  }

  assert {
    condition     = aws_eks_pod_identity_association.rds_iam_test.namespace == "wordpress-test" && aws_eks_pod_identity_association.rds_iam_test.service_account == "rds-iam-test" && aws_eks_pod_identity_association.db_setup.service_account == "db-setup-test" && aws_eks_pod_identity_association.rds_iam_test.cluster_name == "rl-use1"
    error_message = "The pods' roles are bound to their service accounts in wordpress-test on rl-use1."
  }
}

run "one_subnet" {
  command = plan

  variables {
    private_subnet_ids = ["subnet-aaaa"]
  }

  expect_failures = [var.private_subnet_ids]
}

run "proxy_zone_refused" {
  command = plan

  override_data {
    target = data.aws_subnet.private["subnet-bbbb"]
    values = {
      vpc_id               = "vpc-0123456789abcdef0"
      availability_zone_id = "use1-az3"
    }
  }

  expect_failures = [data.aws_subnet.private["subnet-bbbb"]]
}
