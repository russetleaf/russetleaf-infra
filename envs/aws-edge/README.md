# envs/aws-edge: the always-on edge of aws.russetleaf.dev

The part of aws.russetleaf.dev that runs around the clock in russetleaf-aws, for about $1 a month ([Phase 3 step 1.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-12-always-on-edge-envsaws-edge), [ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/), [ADR 3009](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3009-edge-waf-on-cloudfront-free-plan/), [ADR 3010](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3010-aws-site-on-a-subdomain/)): the delegated, DNSSEC-signed Route 53 zone, the CloudFront distribution on the flat-rate Free plan with its five-rule edge web ACL, which serves the offline page with status 503 whenever the demo stack is down, and the buckets, keys and secret that outlive every demo. The demo stack, `envs/aws`, reads this root module's outputs. The step's spec is `docs/specs/phase-3/1.2-always-on-edge.md` in russetleaf-docs.

## Files

- `versions.tf`: the OpenTofu and provider versions, the S3 backend under the key `envs/aws-edge/terraform.tfstate`, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the AWS provider, limited to russetleaf-aws, with the default tags `Project`, `Site=aws`, `Env=prod`, `Stack=edge` and `ManagedBy`; the Cloudflare provider, which reads its token from `CLOUDFLARE_API_TOKEN`; and the random provider.
- `edge.tf`: the edge web ACL `rl-aws-edge` (module [`waf-web-acl`](../../modules/waf-web-acl/README.md)), with `SizeRestrictions_BODY` counting (spec decision 3, decided A), and the edge itself (module [`cloudfront-edge`](../../modules/cloudfront-edge/README.md)): the zone and its NS records at Cloudflare, the certificates, the distribution and its Free plan subscription, the origin secret `rl/aws/edge/origin-verify`, SES with DKIM, the keys `alias/rl-aws-rds` and `alias/rl-aws-dnssec`, the key-signing key `rl_aws_ksk` (decision 2, decided A), and the DS record at Cloudflare, last.
- `s3.tf`: the five buckets (module [`s3-bucket`](../../modules/s3-bucket/README.md)), `rl-aws-<purpose>-<suffix>`: `offline`, `media` (versioned, old versions kept 90 days), `loki` (no expiry by default, `loki_expiration_days`, pending decision 9), `tempo` (7 days) and `db-backups` (versioned, 30 days, under its own key), and the offline page, `offline/index.html`, uploaded from this folder so its content is reviewed in pull requests.
- `kms.tf`: the database dumps' key `alias/rl-aws-db-backups` ([ADR 1043](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1043-database-encryption/)), administered by the key custodians and used, through S3 and for the backup bucket only, by the roles in `db_backup_writer_arns` and `db_backup_reader_arns`, both empty until the steps that build those roles.
- `secrets_key.tf`: the demo stack's secrets key `alias/rl-aws-secrets` (step 1.6 spec decision 7, decided B on 2026-12-29), for every Secrets Manager entry of `envs/aws`: the `wordpress` and Valkey secrets, the master user's secret that RDS manages, and step 1.7's hand-set entries. The key custodians administer it; the demo apply role (and any role in `secrets_key_extra_writer_arns`) writes through Secrets Manager and lets RDS take its grant; only External Secrets, the RDS Proxy and the `db-setup` Job decrypt, through Secrets Manager only. The demo-stack roles are matched by `aws:PrincipalArn`, so the policy holds while they do not exist.
- `outputs.tf`: the values `envs/aws` reads: the zone ID, the certificate ARNs, the origin secret's header and ARN, the bucket names and the keys' ARNs.
- `aws-edge.auto.tfvars.example`: the variables that are kept out of Git. Copy it to `aws-edge.auto.tfvars`, which Git ignores, and fill it in.
- `tests/`: `tofu test` with mocked providers, which needs no credentials.

Every resource that must outlive a demo has `prevent_destroy`: the zone, the distribution, the five buckets, the four keys and the secret. Removing one takes a deliberate change to the code. The DNSSEC key goes last of all, after the DS record is gone and its TTL has passed, as AWS's order for disabling DNSSEC requires.

The replication of the media and backup buckets to the Backup account waits for Phase 1 step 2.5 (spec decision 5, decided B; improvement I1-172 in russetleaf-docs): until then both buckets stay in russetleaf-aws only, versioned.

## State

The state is in the S3 bucket that `bootstrap/` created in russetleaf-shared-services, under the key `envs/aws-edge/terraform.tfstate`, with the backend set up on the workstation as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`). OpenTofu refuses to write the state, or a saved plan, unencrypted (`enforced = true`). The state holds the origin secret's value, which CloudFront's origin configuration needs.

## Running it

Once russetleaf-infra pull request #146 is merged, every pull request validates this root module and runs its tests in the `opentofu-pr` workflow's `static` job (improvement I1-193 in russetleaf-docs). CI plans and applies it with step 1.1's roles once the pipeline knows the folder (step 1.9); nothing here has been applied. Locally, the same checks run, with no credentials:

```bash
tofu init -backend=false
tofu validate
tofu test
```

The order of the first apply matters for DNSSEC: the module adds the DS record at Cloudflare only after signing is on and the key-signing key is active, so the chain of trust never points at a missing key. To undo DNSSEC, remove the DS record first, wait for its TTL, and only then disable signing ([Disabling DNSSEC signing](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/dns-configuring-dnssec-disable.html)).

A change to the offline page shows within 5 minutes: the object's `Cache-Control` is `max-age=300`, which CloudFront's managed `CachingOptimized` policy follows.

## Pending

These need the operator. The first apply must not happen until decisions 6 to 9 and 11 are answered, as the [step 1.2 spec](https://docs.russetleaf.dev/specs/phase-3/1.2-always-on-edge/#decisions) says; decision 10 and the two step 1.6 decisions do not hold it. Decisions 6 to 11 are pending decision briefs in the step 1.2 spec, and the last two are pending decision briefs in the [step 1.6 spec](https://docs.russetleaf.dev/specs/phase-3/1.6-database-and-cache/#decisions). Decisions 6 to 9, the origin secret's key (the `CKV_AWS_149` skip in `modules/cloudfront-edge/secrets.tf`) and the IAM Identity Center writer are marked `PENDING` in the code. Recording the answers here is improvement I1-194 in russetleaf-docs.

- **Decision 6, the backup key (pending):** [ADR 1043](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1043-database-encryption/) asks for SSE-KMS with a customer managed key on database backups, which the spec's list of keys did not name; `alias/rl-aws-db-backups` (`kms.tf`) is built as the spec's recommendation, A. Under B, the key is removed and the bucket uses SSE-S3.
- **Decision 7, the key custodians (pending):** KMS refuses a new key whose policy would not let the principal creating it change the policy later, so the role that applies this root module must be in `key_administrator_arns`. The spec recommends B, the apply role `rl-aws-github-edge-apply` and the operator's IAM Identity Center admin role. The variable has no default, since its ARNs hold the account ID.
- **Decision 8, the Cloudflare token (pending):** which API token CI sets in `CLOUDFLARE_API_TOKEN` for the russetleaf.dev zone's NS and DS records. The spec recommends A, a new account token `rl-aws-opentofu` with DNS edit on russetleaf.dev only.
- **Decision 9, the Loki bucket's expiry (pending):** the input `loki_expiration_days` defaults to null, the spec's recommendation, A: no expiry rule, with Loki's compactor keeping 14 days. Grafana warns, and `envs/onprem` found, that a blanket expiry rule can delete objects Loki still needs. Setting 14 builds B, the plan as written; values under 14 are refused.
- **Step 1.2 decision 10, the uptime check's Slack channels (pending):** which Slack channels the external uptime check of aws.russetleaf.dev posts to (`#rl-aws-alerts`, `#rl-critical` or both), given Better Stack's single-channel Slack integration. Nothing in this root module depends on it.
- **Step 1.2 decision 11, forwarding `Host` to the ALB (pending):** whether the edge's default behavior forwards the viewer's `Host` to the ALB, for step 3.1's sign-in. `modules/cloudfront-edge` is built as the plan is written, with the managed origin request policy `AllViewerExceptHostHeader`.
- **Step 1.6, the origin secret's key (pending, cryptography):** whether `rl/aws/edge/origin-verify` moves from the AWS managed key `aws/secretsmanager` to `alias/rl-aws-secrets`. `modules/cloudfront-edge` encrypts it with the AWS managed key until it is answered.
- **Step 1.6 RDS IAM spike decision 2, the IAM Identity Center writer (pending):** whether the operator's IAM Identity Center role becomes a writer of `alias/rl-aws-secrets` through `secrets_key_extra_writer_arns`. The input defaults to an empty list; leave it unset until the decision is answered.
