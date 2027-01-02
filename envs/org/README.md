# envs/org: the AWS Organization

The Organization, its accounts and IAM Identity Center, managed from the management account ([Phase 1 step 2.0](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-20-aws-organization-and-accounts-security-reference-architecture), [ADR 1019](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1019-aws-multi-account-sra/)). It is applied from the workstation with the `rl-mgmt-admin` profile, never with root.

## Files

- `versions.tf`: the OpenTofu and AWS provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the AWS provider, limited to the management account, with the project's default tags.
- `organization.tf`: the Organization, its policy types, centralized root access and the OUs.
- `accounts.tf`: the member accounts, each in its OU, with its root email from `org.tfvars`.
- `budgets.tf`: the consolidated budget and Cost Anomaly Detection's monitor and alert subscription, made by hand in step 0.1 and imported once in step 2.0, the cost allocation tags, and one budget for each member account.
- `delegated-admins.tf`: Security Tooling as the delegated administrator for CloudTrail, Config and IAM Access Analyzer (GuardDuty and Security Hub CSPM follow in step 2.1b).
- `contacts.tf`: the Billing, Operations and Security alternate contacts on every account; the management account's, set by hand in step 0.1, imported once in step 2.0.
- `policies.tf`: the declarative policy for EC2, the AI services opt-out and the tag policy, attached to the Policy Staging OU first.
- `scps.tf` and `rcps.tf`: the service control policies and the resource control policies, attached to the Policy Staging OU first, with the policy documents in `policies/`. Each document starts from AWS's example policies, and the comments in these files say where it differs.
- `rollout.tf`: the SCPs and RCPs on the real OUs, and the management policies on the root; a new or changed policy goes from Policy Staging to one account in each real OU, then to the OUs or the root, then off the accounts, as the file's comment says.
- `identity-center.tf`: the operator's user, the permission sets and the account assignments.
- `org.tfvars.example`: the variables that are kept out of Git. Copy it to `org.tfvars`, which Git ignores, and fill it in.

## State

The state is in the S3 bucket that `bootstrap/` created in russetleaf-shared-services, under the key `envs/org/terraform.tfstate`, with the backend set up on the workstation as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`); the management-account provider keeps its own profile. OpenTofu refuses to write the state, or a saved plan, unencrypted (`enforced = true`). The bucket is versioned, so a damaged state is restored from an earlier version. If the state is ever lost altogether, the resources are imported again: restore `imports.tf` from the pull request that first imported them, russetleaf-infra #12 (`git fetch origin pull/12/head`, then `git show e269374:envs/org/imports.tf > imports.tf`), a file of import blocks that look up every ID, for what Part 2 of the [AWS management account setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/aws-management-account/) made in the console; add the consolidated budget's import block from russetleaf-infra #17 (`git show 7683706:envs/org/budgets.tf`, the `import` block at its top), the Cost Anomaly Detection import blocks from russetleaf-infra #18's description (their ARNs from `aws ce get-anomaly-monitors` and `aws ce get-anomaly-subscriptions`), and import blocks for anything created since, plan and apply, then delete the file again.

## Running it

In a terminal in this folder, with the CLI signed in (`aws sso login --sso-session russetleaf` when the session has expired, where the AWS access portal asks, in the order it shows them, for the Identity Center user's name and then its password, both from the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a YubiKey touch (no PIN), then approval on a screen for the client whose name begins with `botocore-client-` (select its allow button)) and the backend set up once ([bootstrap README](../../bootstrap/README.md#state)), so that direnv has set the passphrase.

First the read-only checks: the branch, the management account's sign-in, the variables direnv sets, and the variables file:

```bash
git branch --show-current
aws sts get-caller-identity --profile rl-mgmt-admin --query Arn --output text
env | grep -E '^(TF_VAR_state_passphrase|TF_CLI_ARGS_init)=' | cut -d= -f1
ls org.tfvars
```

Expected: the branch being applied; an ARN with `AWSReservedSSO_admin_`; `TF_VAR_state_passphrase` and `TF_CLI_ARGS_init` (names only, never values); and `org.tfvars`. If the sign-in fails, sign in as above; if a variable is missing, direnv has not loaded the folder's `.envrc` (it loads when the prompt returns in this folder, once `direnv allow .` was given); if `org.tfvars` is missing, copy it from `org.tfvars.example` and fill it in. Change nothing until all four hold.

Then:

```bash
export AWS_PROFILE=rl-mgmt-admin
tofu init
tofu plan -var-file=org.tfvars -out=org.tfplan
tofu show -json org.tfplan > /dev/shm/org-plan.json
python3 ../../tools/check_plan.py /dev/shm/org-plan.json; rm -f /dev/shm/org-plan.json
```

Expected: `tofu init` ends `OpenTofu has been successfully initialized!`, and the plan ends with its `Plan:` line (or `No changes.`). The plan is checked with `tools/check_plan.py` (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer), as CI checks `envs/github`'s; its JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. Expected: `0 problem(s)`; any problem is fixed before the apply. A policy unknown until the apply (one that depends on a resource the same apply creates) counts as a problem unless its address is named with `--allow-unknown <address>`: it is then printed as `allowed unknown: <address> (check after apply)`, and the procedure checks the applied policy right after the apply (`get-key-policy` or `get-policy`, then Access Analyzer's `validate-policy`).

Read the plan, then apply that saved plan, which is encrypted like the state:

```bash
tofu apply org.tfplan
rm org.tfplan
```

Expected: `Apply complete! Resources: <n> added, <n> changed, <n> destroyed.`, with the numbers of the plan's `Plan:` line. A saved plan is applied without a further question.

Finish by locking Bitwarden and clearing the passphrase from the shell:

```bash
bw lock
unset BW_SESSION TF_VAR_state_passphrase
```

## Known issue: removing a policy type

Removing a value from `enabled_policy_types` (for example, to roll a policy type back) hits the AWS provider's open bug [#50386](https://github.com/hashicorp/terraform-provider-aws/issues/50386), in every release since 6.33.0 (still open, and the pinned 6.75.0 affected, checked 2027-01-02): AWS disables the type, but the apply then fails after about two and a half minutes with `waiting for Organizations Organization policy (<TYPE>) disable: couldn't find resource (21 retries)`. Each apply disables one type. Plan and apply again, one type at a time, until the plan shows no changes; then check the root's policy types with `aws organizations list-roots`. Adding a policy type, as a build from scratch does, is not affected. Tracked as improvement I1-17 in the Phase 1 improvements list.

## Known issue: an assignment in a new account

Identity Center creates a permission set's role in an account when the permission set is assigned in that account, not when the account is created: "When you assign a permission set, IAM Identity Center creates corresponding IAM Identity Center-controlled IAM roles in each account, and attaches the policies specified in the permission set to those roles" ([AWS, Manage AWS accounts with permission sets](https://docs.aws.amazon.com/singlesignon/latest/userguide/permissionsetsconcept.html)). AWS gives no time for a new account's IAM to be ready for that. On 2026-12-19 one of three assignments in a new account, started 10 seconds after the account joined, failed with `waiting for SSO Account Assignment ... unexpected state 'FAILED' ... The security token included in the request is invalid. (Service: AmazonIdentityManagement; ... Error Code: InvalidClientTokenId ...)`. The account itself is created and kept in the state. Wait a few minutes, then plan and apply again: the plan adds only the failed assignment. The wait rests only on that 2026-12-19 failure, since AWS states no timing.
