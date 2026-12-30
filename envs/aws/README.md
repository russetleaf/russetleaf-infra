# envs/aws: the aws.russetleaf.dev demo stack

The part of aws.russetleaf.dev that exists only during a demo, in russetleaf-aws: created by the `demo-up` workflow and destroyed by `demo-down` after every demo ([ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/)). [Phase 3 step 1.3](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-13-network-envsaws) adds the network; the EKS cluster, Karpenter, the databases and caches, and the application's resources join it in steps 1.4 to 1.7. The always-on edge is `envs/aws-edge`. The step's spec is `docs/specs/phase-3/1.3-network.md` in russetleaf-docs.

## Files

- `versions.tf`: the OpenTofu and provider versions, the S3 backend under the key `envs/aws/terraform.tfstate`, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). The provider's exact version is pinned by `.terraform.lock.hcl`.
- `providers.tf`: the AWS provider, limited to russetleaf-aws, with the default tags `Project`, `Site=aws`, `Env=prod`, `Stack=demo` and `ManagedBy`; the demo apply role may create only resources tagged `Stack=demo`, and `demo-down`'s leftovers check finds anything a destroy missed by that tag.
- `network.tf`: the demo VPC through the module [`vpc-network`](../../modules/vpc-network/README.md): `rl-use1-vpc` on `10.30.0.0/16` across `us-east-1a`, `-b` and `-c`, a public and a private subnet in each with the Load Balancer Controller's and Karpenter's tags, three zonal NAT gateways `rl-use1-nat-a` to `-c` (spec decision 1, decided B), the S3 gateway endpoint and the interface endpoints, the default security group with no rules, flow logs at a 60-second interval (decision 6, decided B) and Resolver query logs to Log Archive, and DNS Firewall: the allow-list, rules for AWS's managed malware and botnet lists above it (decision 5, decided C; whether they block in the first demo is pending, as "Alert first, then block" says), fail closed (decision 2), `NODATA` for a blocked lookup (decision 3), and no mutation protection on the association (decision 4).
- `dns-allowed-domains.txt`: the allow-list, one name per line, so every addition is reviewed in a pull request.
- `outputs.tf`: the VPC, subnet and endpoint security group IDs, for the later steps' resources in this root module.
- `aws.auto.tfvars.example`: the variables kept out of Git: the account ID, the Log Archive bucket (`envs/security`'s output `network_logs_bucket_arn`) and the IDs of AWS's managed domain lists. Copy it to `aws.auto.tfvars`, which Git ignores, and fill it in.
- `.envrc`: the S3 backend's profile and KMS key, and the state passphrase from Secrets Manager, as the [bootstrap README](../../bootstrap/README.md#state) describes.
- `tests/`: `tofu test` with a mocked provider, which needs no credentials.

## Alert first, then block

The first demo runs DNS Firewall's catch-all rule in `ALERT` mode (`dns_firewall_mode`). The managed malware and botnet list rules take the same mode as built, but whether they alert in the first demo or block from it is pending the operator: the step 1.3 spec's [pending decision 1 of 10, on the managed-list rules in the first demo](https://docs.russetleaf.dev/specs/phase-3/1.3-network/#pending-decision-2026-12-29-the-managed-list-rules-in-the-first-demo), whose option B is what is built; option A would make them block always. The Resolver query logs in Log Archive record every lookup with the firewall's action, so any name the stack needs that `dns-allowed-domains.txt` lacks shows as an alert. Once a demo shows none, a pull request changes `dns_firewall_mode`'s default to `BLOCK`, from which a lookup outside the list gets `NODATA`.

## Before the first apply

- NAT egress is blocked until the step 1.3 spec's [pending decision 4 of 10, on the VPC Block Public Access exclusions](https://docs.russetleaf.dev/specs/phase-3/1.3-network/#pending-decision-2026-12-29-the-vpc-block-public-access-exclusions) is answered and its exclusions are built: the organization's declarative policy sets VPC Block Public Access to `block_bidirectional`, and this root creates no exclusion, so the NAT gateways cannot reach the internet and the nodes' egress fails.
- `envs/security` is applied first, so the Log Archive bucket `rl-org-network-logs-<suffix>` and its policy exist before the flow logs and query logging are created here.
- The default VPCs of russetleaf-aws are removed once, in every enabled Region, with `scripts/aws/delete-default-vpcs.sh`, as for the other accounts; OpenTofu does not manage them in a stack destroyed after every demo.
- `demo-up` and `demo-down` need the three variables of `aws.auto.tfvars.example` as `TF_VAR_aws_account_id`, `TF_VAR_log_archive_bucket_arn` and `TF_VAR_dns_firewall_managed_threat_list_ids`, since the account ID stays out of the public repo. Where the workflows read them from is set by the step 1.1 spec's decision 4, which is pending the operator; the minimal workflows do not pass them yet.

## State

The state is in the S3 bucket that `bootstrap/` created in russetleaf-shared-services, under the key `envs/aws/terraform.tfstate`, with the backend set up on the workstation as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`). OpenTofu refuses to write the state, or a saved plan, unencrypted (`enforced = true`).

## Running it

`demo-up` applies and `demo-down` destroys this root module with `rl-aws-github-demo-apply`, each approved in the `apply` environment; it is never applied on a merge. Nothing here has been applied. Locally, only the checks run, with no credentials:

```bash
tofu init -backend=false
tofu validate
tofu test
```
