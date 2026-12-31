# envs/security: the organization's security services

The organization's security services, run from Security Tooling as the delegated administrator ([Phase 1 step 2.1b](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-21b-organization-security-services), [spec](https://docs.russetleaf.dev/specs/phase-1/2.1b-organization-security-services/)). Security Tooling's delegated administrator registrations, the policy types and the delegation policy are in `envs/org`.

## Files

- `versions.tf`: the OpenTofu and provider versions, the S3 backend (key `envs/security/terraform.tfstate`) and the state encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: one AWS provider per account, with the operator's `rl-<code>-admin` profile, in `us-east-1`; resources in `us-west-2` set `region`.
- `config.tf` and `modules/config-recorder/`: Log Archive's Config bucket `rl-org-config-<suffix>` and its key `alias/rl-org-config`, and a recorder recording every supported type in every account and both Regions, the global IAM types only in `us-east-1`.
- `securityhub.tf`: the finding aggregator into `us-east-1`; the standards are set by the Organizations policy in `policies/securityhub-cspm.json`.
- `security-events.tf` and `modules/security-event-forwarding/`: the security events sent to the `security` tenant of Loki on `rl-onprem` ([step 7.15 spec](https://docs.russetleaf.dev/specs/phase-1/7.15-security-detections/), decision 1: A). Every account forwards, from each Region, GuardDuty's findings (Security Tooling only) and the CloudTrail management events of the CIS monitoring items to Security Tooling's event bus `rl-org-security-events`, whose one rule sends them to the Firehose stream `rl-org-security-events`, which pushes them to `https://aws-events.russetleaf.dev`. Firehose's access key is `rl/org/security-events/firehose-access-key`, whose value is set by hand (OpenTofu writes a placeholder and ignores the value afterwards); records Alloy refuses go to `rl-org-security-events-failed-<suffix>`, kept 30 days, and delivery errors to `/rl/org/firehose/security-events`.
- `security.tfvars.example`: the account IDs, which are kept out of Git. Copy it to `security.tfvars`, which Git ignores, and fill it in.

## State

On the S3 backend, set up once per clone as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`).

## Running it

In a terminal, with the CLI signed in (`aws sso login --sso-session russetleaf` when the session has expired, where the AWS access portal asks, in the order it shows them, for the Identity Center user's name and then its password, both from the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a YubiKey touch (no PIN), then approval on a screen for the client whose name begins with `botocore-client-` (select its allow button)). Enter the folder in a command of its own, since direnv sets the passphrase only when the prompt returns:

```bash
cd ~/GitHub/russetleaf-infra/envs/security
```

Then the read-only checks: the branch, the Security Tooling sign-in, the variables direnv set when the prompt returned, and the variables file:

```bash
git branch --show-current
aws sts get-caller-identity --profile rl-security-admin --query Arn --output text
env | grep -E '^(TF_VAR_state_passphrase|TF_CLI_ARGS_init)=' | cut -d= -f1
ls security.tfvars
```

Expected: the branch being applied; an ARN with `AWSReservedSSO_admin_`; `TF_VAR_state_passphrase` and `TF_CLI_ARGS_init` (names only, never values); and `security.tfvars`. If the sign-in fails, sign in as above; if a variable is missing, direnv has not loaded the folder's `.envrc` (`direnv allow .` must have been given once, as the [bootstrap README](../../bootstrap/README.md#state) describes); if `security.tfvars` is missing, copy it from `security.tfvars.example` and fill it in. Change nothing until all four hold.

Then:

```bash
tofu init
tofu plan -var-file=security.tfvars -out=security.tfplan
tofu show -json security.tfplan > /dev/shm/security-plan.json
AWS_PROFILE=rl-security-admin python3 ../../tools/check_plan.py /dev/shm/security-plan.json; rm -f /dev/shm/security-plan.json
```

Expected: `tofu init` ends `OpenTofu has been successfully initialized!`, and the plan ends with its `Plan:` line (or `No changes.`). The plan is checked with `tools/check_plan.py` (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer), as CI checks `envs/github`'s; its JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. Expected: `0 problem(s)`; any problem is fixed before the apply. A policy unknown until the apply (one that depends on a resource the same apply creates) counts as a problem unless its address is named with `--allow-unknown <address>`: it is then printed as `allowed unknown: <address> (check after apply)`, and the procedure checks the applied policy right after the apply (`get-key-policy` or `get-policy`, then Access Analyzer's `validate-policy`). Access Analyzer is called with the AWS CLI, which needs a profile of its own: the folder's `.envrc` gives one to OpenTofu only (`AWS_PROFILE=rl-security-admin` on the command).

Review the plan, then apply that saved plan (`tofu apply security.tfplan`) and delete it (`rm security.tfplan`). Expected: `Apply complete! Resources: <n> added, <n> changed, <n> destroyed.`, with the numbers of the plan's `Plan:` line.

## Until I1-27: the standards policy by the AWS CLI

Until the AWS provider accepts the `SECURITYHUB_CSPM_POLICY` type ([improvement I1-27](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/)), the policy type is enabled, the policy `SecurityHubCspmStandards` created from `policies/securityhub-cspm.json` and attached to the root with the AWS CLI, as on 2026-12-21. I1-27 replaces this section with OpenTofu code and import blocks.

`envs/org` ignores the root's policy types meanwhile, so its applies leave this type enabled. With the CLI signed in, in this folder, first enable the type from the management account; AWS enables it in the background, so the loop waits for `final: ENABLED`:

```bash
q='Roots[0].PolicyTypes[?Type==`SECURITYHUB_CSPM_POLICY`].Status'
root="$(aws organizations list-roots --profile rl-mgmt-admin \
  --query 'Roots[0].Id' --output text)"
aws organizations enable-policy-type --profile rl-mgmt-admin \
  --root-id "${root}" --policy-type SECURITYHUB_CSPM_POLICY \
  --query 'Root.PolicyTypes[?Type==`SECURITYHUB_CSPM_POLICY`].Status' \
  --output text
for i in $(seq 1 24); do
  s="$(aws organizations list-roots --profile rl-mgmt-admin \
    --query "${q}" --output text)"
  [ "${s}" = ENABLED ] && break
  sleep 5
done
echo "final: ${s}"
```

Then create the policy and attach it from Security Tooling, the delegated administrator, which the delegation policy in `envs/org` allows; `list-targets-for-policy` prints `ROOT`:

```bash
pid="$(aws organizations create-policy --profile rl-security-admin \
  --name SecurityHubCspmStandards --type SECURITYHUB_CSPM_POLICY \
  --description "Security Hub CSPM: FSBP and CIS v5.0.0 in every account (step 2.1b)" \
  --content file://policies/securityhub-cspm.json \
  --tags Key=Project,Value=russetleaf Key=Site,Value=shared \
    Key=Env,Value=shared Key=ManagedBy,Value=opentofu \
  --query 'Policy.PolicySummary.Id' --output text)"
aws organizations attach-policy --profile rl-security-admin \
  --policy-id "${pid}" --target-id "${root}"
aws organizations list-targets-for-policy --profile rl-security-admin \
  --policy-id "${pid}" --query 'Targets[].Type' --output text
```

A change to the policy's content is made in the JSON file, then sent with `aws organizations update-policy --profile rl-security-admin --policy-id <id> --content file://policies/securityhub-cspm.json`. Within minutes Security Tooling lists the other six accounts as members in both Regions, with each account's standards `PENDING`, then `READY`.
