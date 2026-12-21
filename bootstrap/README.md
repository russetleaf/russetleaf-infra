# bootstrap: the state bucket, the state passphrase and the GitHub OIDC roles

What every other root module needs before it can run on the S3 backend or from GitHub Actions ([Phase 1 step 2.1](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-21-bootstrap-state-bucket-and-ci-roles), [spec](https://docs.russetleaf.dev/specs/phase-1/2.1-opentofu-bootstrap/)). It is applied from the workstation only, with the operator's admin profile for each account; no CI role can change it.

## Files

- `versions.tf`: the OpenTofu and provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: one AWS provider per member account CI reaches, each limited to its account; none for the management account.
- `state-bucket.tf`: the state bucket in russetleaf-shared-services, `rl-org-opentofu-state-<suffix>`, its KMS key `alias/rl-org-opentofu-state` and its bucket policy: TLS only, and each plan and apply role limited to its own environments' state and lock objects.
- `passphrase.tf`: the secret `rl/org/opentofu/state-passphrase` with its own KMS key `alias/rl-org-opentofu-passphrase`, readable only by the plan and apply roles and the operator's `admin` and `break-glass` sessions. Its value is written once from `TF_VAR_state_passphrase` through a write-only argument, so it is not in this module's state.
- `github-roles.tf` and `modules/github-roles/`: in each account, GitHub's OIDC provider and the roles `rl-<account code>-github-plan` (pull requests, and the `opentofu-drift` workflow on `main`), `rl-<account code>-github-apply` (the `apply` environment only) and `rl-<account code>-github-audit` (the `prowler` workflow on `main`); the audit role alone in russetleaf-backup and russetleaf-policy-test.
- `state-access.tf`: the plan and apply roles' own policies for their state, the bucket's key and the passphrase.
- `policies/prowler-additions.json`: Prowler's `prowler-additions-policy.json` at the commit named in `github-roles.tf`, without `securityhub:BatchImportFindings`, so the audit role stays read-only.
- `bootstrap.tfvars.example`: the account IDs, which are kept out of Git. Copy it to `bootstrap.tfvars`, which Git ignores, and fill it in.

## State

The first apply uses local, encrypted state. The state then moves into the bucket it created, under the key `bootstrap/terraform.tfstate` (`tofu init -migrate-state`), and the local copy is deleted once a plan from the bucket shows no changes. If the bucket is ever lost, this module is applied again from local state, as the first time.

## Running it

Setup guides and the step's hand-off give the exact commands. In short, in a terminal in this folder, with the CLI signed in, Bitwarden unlocked on its own, and the passphrase read into the terminal without showing it:

```bash
export TF_VAR_state_passphrase="$(bw get password 'OpenTofu russetleaf - state passphrase')"
tofu init
tofu plan -var-file=bootstrap.tfvars -out=bootstrap.tfplan
```

Review the plan, then apply that saved plan (`tofu apply bootstrap.tfplan`), delete it, lock Bitwarden and unset the variable.
