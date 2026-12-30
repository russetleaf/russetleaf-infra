# The `rds-mariadb` module

RDS for MariaDB behind RDS Proxy for aws.russetleaf.dev, built to the [step 1.6 spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.6-database-and-cache.md) of the Phase 3 plan and [ADR 3007](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3007-rds-mariadb-with-rds-proxy/):

- **The instance:** MariaDB 11.4 (11.4.10 by default), Multi-AZ `db.t4g.medium` in the private subnets, the master password managed by RDS in Secrets Manager, a parameter group requiring TLS 1.2 or later, automated backups kept 7 days, CloudWatch Database Insights in Standard mode, storage and Database Insights encrypted with the customer-managed key `alias/rl-aws-rds` from `envs/aws-edge` ([ADR 1043](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1043-database-encryption/)), no deletion protection, and a final snapshot named `<instance>-final-<yyyymmddthhmmssz>` in lower case on every destroy (`rl-aws-wordpress-final-20261227t150000z`). The time in the name is the plan time of the apply that created the instance (`plantimestamp()`), not the time of the destroy: OpenTofu passes the identifier stored at creation to the delete call. Each demo creates one instance and takes one final snapshot, so the names still sort in the order the snapshots were taken.
- **The restore logic:** the Resource Groups Tagging API lists the account's tagged RDS snapshots (an empty list does not fail, as the `aws_db_snapshot` data source would), the names that match the final-snapshot pattern are sorted, and the newest is restored; with none, the instance starts empty. The final snapshots carry the instance's tags (`copy_tags_to_snapshot`, and the provider's default tags), which the API needs to list them. `snapshot_identifier` and `final_snapshot_identifier` are ignored after creation, so a later plan never replaces the running database.
- **The proxy:** engine family `MYSQL`, TLS required, clients logging in with IAM tokens. How the proxy logs in to the database is `proxy_auth_scheme`: `IAM_AUTH` (end-to-end IAM, no secret, IAM database authentication on the instance, the proxy's role with `rds-db:connect` on the application user) or `SECRETS` (the secret `rl/aws/wordpress/db-wordpress`, its password from an ephemeral value through the write-only `secret_string_wo`, the proxy's role reading only that secret, and rotation when a rotation function is given).
- **The security groups:** the EKS pods to the proxy, and the proxy to the instance, on 3306; the EKS pods straight to the instance on 3306, from the same groups as the proxy's rule, for the `db-setup` Job, which logs in as the master user with the RDS-managed secret only its own role reads, over TLS (`require_secure_transport`), so the proxy never holds the master credential (the step 1.6 spec's decision 8, decided 2026-12-29: B); under `SECRETS`, also the proxy to the Secrets Manager interface endpoint's security group on 443, to read its secret (`secrets_manager_endpoint_security_group_id`). The endpoint group must admit 443 from the proxy: `modules/vpc-network`'s endpoint group already admits 443 from the whole VPC range, the proxy's network interfaces included, so the root module adds no rule to it. Nothing else.

No root module calls it yet. The tests (`tests/`) run with a mocked provider in CI's `static` job and cover both restore cases.

The names follow the step 1.6 spec's decision 1, decided 2026-12-29: A, as the naming standard's AWS table gives them: `name` defaults to `rl-aws-wordpress`, the site scope, for the instance, the proxy and the subnet and parameter groups, and `final_snapshot_prefix` to `rl-aws-wordpress-final`.

How the proxy logs in to the database follows the step 1.6 spec's decision 2, decided 2026-12-29: A. The spike tests end-to-end IAM from RDS Proxy to MariaDB; if it passes, `proxy_auth_scheme` is `IAM_AUTH`: no `wordpress` secret and no rotation, the proxy's role has `rds-db:connect` on the `wordpress` user, and the `db-setup` Job (step 3.1) creates `wordpress` with the AWS authentication plugin. Only if it fails is `proxy_auth_scheme` `SECRETS`, with the rotation function built. The input keeps no default until the spike's result is known.

The secrets follow the step 1.6 spec's decision 7, decided 2026-12-29: B: `secrets_kms_key_arn` takes the demo stack's secrets key `alias/rl-aws-secrets` from `envs/aws-edge` (its output `secrets_kms_key_arn`) for the master user's secret that RDS manages (`master_user_secret_kms_key_id`, which RDS cannot change once it manages the secret) and the `wordpress` secret. Under `SECRETS`, the proxy's role gets `kms:Decrypt` on the key through Secrets Manager, for its own secret only (the `kms:EncryptionContext:SecretARN` condition); the key's policy names it, External Secrets and `db-setup` as its only readers. The input has no default and refuses null, which would fall back to `aws/secretsmanager`.

The error and slow query log groups, kept 7 days, use CloudWatch Logs' own encryption, with no customer managed key. This is pending the operator, as a cryptography choice: the step 1.6 spec's pending decision of 2026-12-29 on the RDS log groups' key. Step 1.4's decision 8 covers only the EKS audit log. The groups are built as that brief's option A, and under B they would take `alias/rl-aws-rds`.

## Inputs with no default

Each input below has no default, so a root sets it (the decisions are in the step 1.6 spec):

- **The spike's result for decision 2:** `proxy_auth_scheme`, `IAM_AUTH` once the end-to-end IAM test passes, `SECRETS` if it fails (decision 2 itself is decided, above).
- **Decision 3, GuardDuty RDS Protection, decided 2026-12-29: A:** `guardduty_rds_login_monitoring`, true, since login monitoring is on organization-wide. The setting itself is `rds_login_events` in `envs/security/policies/guardduty-protection-plans.json`, which this module does not change; when true, the module refuses an engine version before 11.4.10, the first 11.4 release whose logins GuardDuty monitors.

Not in this module: **decision 4, the snapshot housekeeping, decided 2026-12-29: A,** a step at the end of `demo-down` (step 5.1) that matches the `final_snapshot_prefix` output; and **decision 5, GuardDuty Lambda Protection,** which lapsed with decision 4's answer.

The `wordpress` secret's rotation function (`wordpress_secret_rotation_lambda_arn`, the plan's alternating-users fallback) is not built here; it is built only if the spike's end-to-end IAM test fails (decision 2, A; `russetleaf-docs` improvement I1-176). The verifier checks the OpenTofu arguments (`default_auth_scheme`, `secret_string_wo`, `database_insights_mode`) and the parameter names (`require_secure_transport`, `tls_version`) against AWS's and the provider's documentation before the first apply, as the spec's tasks say.

The inputs and outputs below are generated by `terraform-docs` in pre-commit.

<!-- vale off -->
<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.75 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.75 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_log_group.db](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_db_instance.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_instance) | resource |
| [aws_db_parameter_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_parameter_group) | resource |
| [aws_db_proxy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_proxy) | resource |
| [aws_db_proxy_default_target_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_proxy_default_target_group) | resource |
| [aws_db_proxy_target.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_proxy_target) | resource |
| [aws_db_subnet_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_subnet_group) | resource |
| [aws_iam_role.proxy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.proxy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_secretsmanager_secret.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret) | resource |
| [aws_secretsmanager_secret_rotation.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_rotation) | resource |
| [aws_secretsmanager_secret_version.app](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version) | resource |
| [aws_security_group.db](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_security_group.proxy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_egress_rule.proxy_to_db](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_egress_rule.proxy_to_secrets_manager](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.db_from_clients](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.db_from_proxy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.proxy_from_clients](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.proxy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.proxy_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_resourcegroupstaggingapi_resources.snapshots](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/resourcegroupstaggingapi_resources) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_allocated_storage"></a> [allocated\_storage](#input\_allocated\_storage) | The instance's gp3 storage, in GiB. | `number` | `20` | no |
| <a name="input_app_username"></a> [app\_username](#input\_app\_username) | The database user WordPress logs in as through the proxy. | `string` | `"wordpress"` | no |
| <a name="input_client_security_group_ids"></a> [client\_security\_group\_ids](#input\_client\_security\_group\_ids) | The security groups allowed to reach the proxy on 3306, and the instance on 3306 for the `db-setup` Job (spec decision 8): the EKS cluster's security group, which the pods' network interfaces use with the VPC CNI (step 1.4). | `list(string)` | n/a | yes |
| <a name="input_engine_version"></a> [engine\_version](#input\_engine\_version) | The MariaDB engine version: the on-premises major version, 11.4. Confirm the latest 11.4 release with `aws rds describe-db-engine-versions --engine mariadb` when the root module is built. | `string` | `"11.4.10"` | no |
| <a name="input_final_snapshot_prefix"></a> [final\_snapshot\_prefix](#input\_final\_snapshot\_prefix) | The final snapshots' names before their time: `<instance>-final`, so a snapshot is `<instance>-final-<yyyymmddthhmmssz>` in lower case (naming standard; step 1.6 spec decision 1, decided 2026-12-29: A); the restore logic finds the newest snapshot by this pattern. The time, in UTC, is when the instance was created (`plantimestamp()` at that apply, the demo's start), not when it was destroyed; one instance and one final snapshot per demo keep the names in the order taken. | `string` | `"rl-aws-wordpress-final"` | no |
| <a name="input_guardduty_rds_login_monitoring"></a> [guardduty\_rds\_login\_monitoring](#input\_guardduty\_rds\_login\_monitoring) | Whether GuardDuty RDS Protection monitors the instance's logins, as set in `envs/security`. When true, the engine version must be 11.4.10 or later, the first 11.4 release GuardDuty supports. Step 1.6 spec decision 3, decided 2026-12-29: A (login monitoring on). | `bool` | n/a | yes |
| <a name="input_instance_class"></a> [instance\_class](#input\_instance\_class) | The DB instance class: `db.t4g.medium` in the Phase 3 design's cost table; the spike uses the smallest class. | `string` | `"db.t4g.medium"` | no |
| <a name="input_kms_key_arn"></a> [kms\_key\_arn](#input\_kms\_key\_arn) | The ARN of the customer-managed key `alias/rl-aws-rds` from `envs/aws-edge` (step 1.2, with prevent\_destroy), for storage, snapshots and Database Insights, as the project's database encryption decision requires. | `string` | n/a | yes |
| <a name="input_log_retention_days"></a> [log\_retention\_days](#input\_log\_retention\_days) | How long CloudWatch Logs keeps the instance's error and slow query logs. | `number` | `7` | no |
| <a name="input_master_username"></a> [master\_username](#input\_master\_username) | The master user's name; its password is generated, stored and rotated by RDS in Secrets Manager (`manage_master_user_password`). | `string` | `"dbadmin"` | no |
| <a name="input_max_allocated_storage"></a> [max\_allocated\_storage](#input\_max\_allocated\_storage) | The limit of storage autoscaling, in GiB. | `number` | `100` | no |
| <a name="input_multi_az"></a> [multi\_az](#input\_multi\_az) | Whether the instance is Multi-AZ: true for the demo stack, false for the spike. | `bool` | `true` | no |
| <a name="input_name"></a> [name](#input\_name) | The name of the DB instance, its proxy, subnet group and parameter group: `rl-<site>-<purpose>`, the site scope (naming standard; step 1.6 spec decision 1, decided 2026-12-29: A). | `string` | `"rl-aws-wordpress"` | no |
| <a name="input_private_subnet_ids"></a> [private\_subnet\_ids](#input\_private\_subnet\_ids) | The private subnets for the instance and the proxy (`modules/network`), in at least two Availability Zones. | `list(string)` | n/a | yes |
| <a name="input_proxy_auth_scheme"></a> [proxy\_auth\_scheme](#input\_proxy\_auth\_scheme) | How the proxy logs in to the database: `IAM_AUTH` (end-to-end IAM; no `wordpress` secret, and IAM database authentication on the instance) or `SECRETS` (the `wordpress` secret, its password set from an ephemeral value through a write-only argument). Clients log in to the proxy with IAM tokens over TLS either way. Step 1.6 spec decision 2, decided 2026-12-29: A: `IAM_AUTH` once the spike's end-to-end IAM test passes; `SECRETS` only if it fails. No default until the spike's result is known. | `string` | n/a | yes |
| <a name="input_region_site_code"></a> [region\_site\_code](#input\_region\_site\_code) | The Region site code that the security groups' names take (naming standard: a resource with no name of its own is `rl-<Region site code>-<purpose>`). | `string` | `"use1"` | no |
| <a name="input_restore_from_final_snapshot"></a> [restore\_from\_final\_snapshot](#input\_restore\_from\_final\_snapshot) | Whether a new instance is restored from the newest final snapshot that matches `final_snapshot_prefix`; with none, or false, it starts empty. False for the spike. | `bool` | `true` | no |
| <a name="input_secrets_kms_key_arn"></a> [secrets\_kms\_key\_arn](#input\_secrets\_kms\_key\_arn) | The ARN of the customer-managed key `alias/rl-aws-secrets` from `envs/aws-edge`, for the master user's secret that RDS manages (`master_user_secret_kms_key_id`) and the `wordpress` secret; the proxy's role gets `kms:Decrypt` on it through Secrets Manager (step 1.6 spec decision 7, decided 2026-12-29: B). | `string` | n/a | yes |
| <a name="input_secrets_manager_endpoint_security_group_id"></a> [secrets\_manager\_endpoint\_security\_group\_id](#input\_secrets\_manager\_endpoint\_security\_group\_id) | Under `SECRETS`, the security group of the Secrets Manager interface endpoint (`modules/vpc-network` output `endpoint_security_group_id`), which the proxy reaches on 443 to read the `wordpress` secret; that group must admit 443 from the proxy (`modules/vpc-network`'s group admits 443 from the whole VPC range, so no rule from `proxy_security_group_id` is needed with it). Not used under `IAM_AUTH`. | `string` | `null` | no |
| <a name="input_site"></a> [site](#input\_site) | The site code that the IAM role's and the secret's names take (naming standard). | `string` | `"aws"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags added to every resource that takes them, beyond the provider's default tags. | `map(string)` | `{}` | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | The demo VPC's ID (`modules/network`, step 1.3). | `string` | n/a | yes |
| <a name="input_wordpress_secret_rotation_lambda_arn"></a> [wordpress\_secret\_rotation\_lambda\_arn](#input\_wordpress\_secret\_rotation\_lambda\_arn) | Under `SECRETS`, the rotation function for the `wordpress` secret (alternating users, every 30 days, the plan's fallback); null builds no rotation. The function is not built by this module: it comes with the spike's result. | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_secret_arn"></a> [app\_secret\_arn](#output\_app\_secret\_arn) | The application user's secret under `SECRETS`; null under `IAM_AUTH`. |
| <a name="output_db_security_group_id"></a> [db\_security\_group\_id](#output\_db\_security\_group\_id) | The instance's security group. |
| <a name="output_final_snapshot_prefix"></a> [final\_snapshot\_prefix](#output\_final\_snapshot\_prefix) | The final snapshots' name prefix, which the housekeeping of step 1.6 decision 4 matches. |
| <a name="output_instance_arn"></a> [instance\_arn](#output\_instance\_arn) | The DB instance's ARN. |
| <a name="output_instance_identifier"></a> [instance\_identifier](#output\_instance\_identifier) | The DB instance's identifier. |
| <a name="output_instance_resource_id"></a> [instance\_resource\_id](#output\_instance\_resource\_id) | The DB instance's resource ID (db-...), which an rds-db:connect on the instance names. |
| <a name="output_master_user_secret_arn"></a> [master\_user\_secret\_arn](#output\_master\_user\_secret\_arn) | The RDS-managed master secret, read by the db-setup Job (step 3.1). |
| <a name="output_proxy_arn"></a> [proxy\_arn](#output\_proxy\_arn) | The proxy's ARN. |
| <a name="output_proxy_endpoint"></a> [proxy\_endpoint](#output\_proxy\_endpoint) | The proxy's endpoint, which WordPress and the Jobs connect to on 3306. |
| <a name="output_proxy_resource_id"></a> [proxy\_resource\_id](#output\_proxy\_resource\_id) | The proxy's resource ID (prx-...), which the clients' rds-db:connect names: `arn:aws:rds-db:<region>:<account>:dbuser:<proxy_resource_id>/<user>` (step 1.7). |
| <a name="output_proxy_security_group_id"></a> [proxy\_security\_group\_id](#output\_proxy\_security\_group\_id) | The proxy's security group. |
| <a name="output_restored_from_snapshot"></a> [restored\_from\_snapshot](#output\_restored\_from\_snapshot) | The final snapshot the instance was planned to restore from; null when it starts empty. |
<!-- END_TF_DOCS -->
<!-- vale on -->
