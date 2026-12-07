# envs/org: the AWS Organization

The Organization, its accounts and IAM Identity Center, managed from the management account ([Phase 1 step 2.0](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-20-aws-organization-and-accounts-security-reference-architecture), [ADR 1019](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1019-aws-multi-account-sra/)). It is applied from the workstation with the `rl-mgmt-admin` profile, never with root.

## Files

- `versions.tf`: the OpenTofu and AWS provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the AWS provider, limited to the management account, with the project's default tags.
- `organization.tf`: the Organization and its service control policies, with the policy documents in `policies/`.
- `identity-center.tf`: the operator's user, the permission sets and the account assignments.
- `imports.tf`: present only until the first apply; it imports what Part 2 of the [AWS management account setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/aws-management-account/) made in the console, looking up each ID, so no ID is written in the repo.
- `org.tfvars.example`: the variables that are kept out of Git. Copy it to `org.tfvars`, which Git ignores, and fill it in.

## State

The state is **local** and encrypted until step 2.1 moves it to the S3 backend: `terraform.tfstate` in this folder, ignored by Git. OpenTofu refuses to write it, or a saved plan, unencrypted (`enforced = true`). If it is lost before step 2.1, the resources are imported again with the import blocks of `imports.tf`, which look up every ID.

## Running it

In a terminal in this folder, with the CLI signed in (`aws sso login --sso-session russetleaf` when the session has expired). Unlock Bitwarden first, on its own, since it asks for the master password:

```bash
export BW_SESSION="$(bw unlock --raw)"
```

Then set the profile and the passphrase, without showing it:

```bash
export AWS_PROFILE=rl-mgmt-admin
export TF_VAR_state_passphrase="$(bw get password 'AWS Org - State Passphrase')"
tofu init
tofu plan -var-file=org.tfvars -out=org.tfplan
```

Read the plan, then apply that saved plan, which is encrypted like the state:

```bash
tofu apply org.tfplan
rm org.tfplan
```

Finish by locking Bitwarden and clearing the passphrase from the shell:

```bash
bw lock
unset BW_SESSION TF_VAR_state_passphrase
```
