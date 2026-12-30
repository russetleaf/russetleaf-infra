# bootstrap: the state bucket, the state passphrase and the GitHub OIDC roles

What every other root module needs before it can run on the S3 backend or from GitHub Actions ([Phase 1 step 2.1](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-21-bootstrap-state-bucket-and-ci-roles), [spec](https://docs.russetleaf.dev/specs/phase-1/2.1-opentofu-bootstrap/)). It is applied from the workstation only, with the operator's admin profile for each account; no CI role can change it.

## Files

- `versions.tf`: the OpenTofu and provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: one AWS provider per member account CI reaches, each limited to its account; none for the management account.
- `state-bucket.tf`: the state bucket in russetleaf-shared-services, `rl-org-opentofu-state-<suffix>`, its KMS key `alias/rl-org-opentofu-state` and its bucket policy: TLS only, and each plan and apply role limited to its own environments' state and lock objects.
- `passphrase.tf`: the secret `rl/org/opentofu/state-passphrase` with its own KMS key `alias/rl-org-opentofu-passphrase`, readable only by the plan and apply roles and the operator's `admin` and `break-glass` sessions. Its value is written once from `TF_VAR_state_passphrase` through a write-only argument, so it is not in this module's state.
- `github-roles.tf` and `modules/github-roles/`: in each account, GitHub's OIDC provider and the role `rl-<account code>-github-audit` (the `prowler` workflow on `main`); in russetleaf-shared-services only, the one account whose root module CI plans and applies (`envs/github`), also `rl-shared-github-plan` (jobs in the `plan` environment, which the operator approves for each pull request's plan, and the `opentofu-drift` workflow on `main`) and `rl-shared-github-apply` (the `apply` environment only). An account gets its plan and apply roles, with their state keys in `state_keys`, only in the change that gives a workflow its root module ([improvement I1-29](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/) for `envs/security`), since every same-repository pull request can assume a plan role and decrypt that account's state. russetleaf-aws, which holds two root modules ([ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/)), gets per-environment roles instead, through the module's `environments` input ([Phase 3 step 1.1 spec](https://docs.russetleaf.dev/specs/phase-3/1.1-ci-roles/)): so far `rl-aws-github-demo-apply`, which only the `demo-up` and `demo-down` workflows can assume, in the `apply` environment on `main`, reading and writing `envs/aws`'s state and reading `envs/aws-edge`'s. Which repository's jobs it trusts is the input `demo_apply_subject`, pending the step 1.1 spec's decision 3 (which runners the demo workflows use): unset, russetleaf-infra's `apply` environment, as built; option A would set a private repository's subject prefix, repository ID and environment.
- `state-access.tf`: the plan and apply roles' own policies for their state, the bucket's key and the passphrase.
- `stack-guard.tf`: the policy `stack-guard` on russetleaf-aws's apply roles, which denies setting the `Stack` tag to another stack's value, removing it, and changing the tags of the other stack's resources.
- `snapshot-prune.tf`: the policy `snapshot-prune` on `rl-aws-github-demo-apply`, for `scripts/aws/prune-final-snapshots.sh` at the end of `demo-down` ([Phase 3 step 1.6 spec](https://docs.russetleaf.dev/specs/phase-3/1.6-database-and-cache/), decision 4): `rds:DeleteDBSnapshot` on the `rl-aws-wordpress-final-*` snapshots in russetleaf-aws's `us-east-1` only, the account taken from `account_ids`, and `rds:DescribeDBSnapshots` on `*` only with `aws:RequestedRegion` `us-east-1`.
- `cost-report-role.tf`: `rl-aws-github-cost-report` in russetleaf-aws, for the daily `demo-cost-report` workflow ([Phase 3 step 4.2 spec](https://docs.russetleaf.dev/specs/phase-3/4.2-cost-review/)): `ce:GetCostAndUsage` only, trusted for that workflow's name in russetleaf-infra's `cost-report` environment on `main`. Pending the operator: the step 4.2 spec's decision 2 (which account the report reads Cost Explorer from), drafted at its recommendation, option A; option B would place `rl-mgmt-github-cost-report` in the management account instead.
- `tests/` and `modules/github-roles/tests/`: `tofu test` on a plan with mocked providers, so no credentials: the roles' names and trust conditions, their state access in every policy that grants it, the Stack guard, the snapshot-prune grant and the cost report role. CI does not run them yet: `opentofu-pr.yml` tests `modules/*` only, and the change that adds these folders (the local branch `agent/ci-tofu-coverage`) waits for the operator's push, since the agents' GitHub App cannot push workflow files. Until it is merged, run them locally (`tofu init -backend=false` and `tofu test` in each folder).
- `ci-secrets.tf`: the secrets `rl/org/github/opentofu-read-app`, `rl/org/github/opentofu-app` and `rl/org/slack/security-webhook`, under their own KMS key `alias/rl-org-ci-secrets`, each readable by one role only (the read app's key and the webhook by Shared Services' plan role, the write app's key by its apply role), with the roles' own policies; the operator puts their values from Bitwarden ([GitHub organization guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/github-organization/), Part 13).
- `policies/prowler-additions.json`: Prowler's `prowler-additions-policy.json` at the commit named in `github-roles.tf`, without `securityhub:BatchImportFindings`, so the audit role stays read-only.
- `bootstrap.tfvars.example`: the account IDs, which are kept out of Git. Copy it to `bootstrap.tfvars`, which Git ignores, and fill it in.

## State

The first apply used local, encrypted state. The state then moved into the bucket it created, under the key `bootstrap/terraform.tfstate` (`tofu init -migrate-state`), and the local copy was deleted once a plan from the bucket showed no changes. If the bucket is ever lost, this module is applied again from local state, as the first time: without the `backend` block, with import blocks for what still exists, then migrated again.

Each folder on the S3 backend (this one, `envs/org` and `envs/onprem`) needs two things on the workstation, once per clone, before `tofu init`:

- `backend.hcl`, ignored by Git since the key's ARN holds an account ID: the backend's `kms_key_id`, the state key's ARN.
- `.envrc`, in Git, loaded by direnv once allowed: it gives `tofu init` the backend's profile, `rl-shared-admin`, and `backend.hcl` (`TF_CLI_ARGS_init`), and reads the state passphrase from Secrets Manager into `TF_VAR_state_passphrase`, without showing it. direnv removes both when the terminal leaves the folder.

In the folder, with the CLI signed in (`aws sso login --sso-session russetleaf` when the session has expired, where the AWS access portal asks, in the order it shows them, for the Identity Center user's name and then its password, both from the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a YubiKey touch (no PIN), then approval on a screen for the client whose name begins with `botocore-client-` (select its allow button)):

```bash
aws kms describe-key --profile rl-shared-admin \
  --key-id alias/rl-org-opentofu-state --query KeyMetadata.Arn \
  --output text | sed 's/.*/kms_key_id = "&"/' > backend.hcl
direnv allow .
direnv exec . tofu init
```

`direnv exec .` loads the folder's `.envrc` for that one command ("Executes a command after loading the first .envrc or .env found in DIR", [direnv(1)](https://direnv.net/man/direnv.1.html)), since direnv itself loads it only when the prompt returns, after every pasted line has run. Expected: `tofu init` ends `OpenTofu has been successfully initialized!`; when the prompt returns, direnv prints `export +TF_CLI_ARGS_init +TF_VAR_state_passphrase`, so later commands in this terminal have both. CI reaches the bucket with its own OIDC roles instead (step 2.4).

## Running it

Setup guides and the step's hand-off give the exact commands. In short, in a terminal in this folder, set up as above, with the CLI signed in:

```bash
tofu plan -var-file=bootstrap.tfvars -out=bootstrap.tfplan
tofu show -json bootstrap.tfplan > /dev/shm/bootstrap-plan.json
AWS_PROFILE=rl-shared-admin python3 ../tools/check_plan.py /dev/shm/bootstrap-plan.json; rm -f /dev/shm/bootstrap-plan.json
```

The plan is checked with `tools/check_plan.py` (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer), as CI checks `envs/github`'s; its JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. Expected: `0 problem(s)`; any problem is fixed before the apply. A policy unknown until the apply (one that depends on a resource the same apply creates) counts as a problem unless its address is named with `--allow-unknown <address>`: it is then printed as `allowed unknown: <address> (check after apply)`, and the procedure checks the applied policy right after the apply (`get-key-policy` or `get-policy`, then Access Analyzer's `validate-policy`). Access Analyzer is called with the AWS CLI, which needs a profile of its own: the folder's `.envrc` gives one to OpenTofu only (`AWS_PROFILE=rl-shared-admin` on the command).

Review the plan, then apply that saved plan (`tofu apply bootstrap.tfplan`) and delete it.
