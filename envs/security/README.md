# envs/security: the organization's security services

The organization's security services, run from Security Tooling as the delegated administrator ([Phase 1 step 2.1b](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-21b-organization-security-services), [spec](https://docs.russetleaf.dev/specs/phase-1/2.1b-organization-security-services/)). Security Tooling's delegated administrator registrations, the policy types and the delegation policy are in `envs/org`.

## Files

- `versions.tf`: the OpenTofu and provider versions, the S3 backend (key `envs/security/terraform.tfstate`) and the state encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: one AWS provider per account, with the operator's `rl-<code>-admin` profile, in `us-east-1`; resources in `us-west-2` set `region`.
- `config.tf` and `modules/config-recorder/`: Log Archive's Config bucket `rl-org-config-<suffix>` and its key `alias/rl-org-config`, and a recorder recording every supported type in every account and both Regions, the global IAM types only in `us-east-1`.
- `securityhub.tf`: the finding aggregator into `us-east-1`; the standards are set by the Organizations policy in `policies/securityhub-cspm.json`.
- `security.tfvars.example`: the account IDs, which are kept out of Git. Copy it to `security.tfvars`, which Git ignores, and fill it in.

## State

On the S3 backend, set up once per clone as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`).

## Running it

In a terminal, with the CLI signed in (`aws sso login --sso-session russetleaf` when the session has expired). Enter the folder in a command of its own, since direnv sets the passphrase only when the prompt returns:

```bash
cd ~/GitHub/russetleaf-infra/envs/security
```

Then:

```bash
tofu init
tofu plan -var-file=security.tfvars -out=security.tfplan
```

Review the plan, then apply that saved plan (`tofu apply security.tfplan`) and delete it.

## Until I1-27: the standards policy by the AWS CLI

Until the AWS provider accepts the `SECURITYHUB_CSPM_POLICY` type ([improvement I1-27](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/)), the policy type is enabled, the policy `rl-org-standards` created from `policies/securityhub-cspm.json` and attached to the root with the AWS CLI; the commands are added here once checked. I1-27 replaces this section with OpenTofu code and import blocks.
