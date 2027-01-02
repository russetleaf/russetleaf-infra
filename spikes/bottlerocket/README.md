# Bottlerocket spike

A throwaway root for the first task of Phase 3 step 1.4: decision 5 of the [step 0.2 spec](https://docs.russetleaf.dev/specs/phase-3/0.2-decisions/) chose Bottlerocket for the EKS nodes if a spike passes, and Amazon Linux 2023 otherwise. The [step 1.4 spec](https://docs.russetleaf.dev/specs/phase-3/1.4-eks-cluster/#tasks) sets the four pass criteria and the AVML check; the hand-off, with each command, its expected result and the cost per hour, is the [Bottlerocket spike setup guide](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/setup/bottlerocket-spike/).

## What it builds

In russetleaf-aws, `us-east-1`, all tagged `Spike=bottlerocket`:

- **Network:** the VPC `rl-use1-bottlerocket-vpc-test` (`10.30.0.0/16`), two private subnets in the zones `use1-az1` and `use1-az2`, one public subnet with one NAT gateway, and a VPC Block Public Access exclusion for egress only.
- **Cluster:** `rl-use1` on Kubernetes 1.37 with the `STANDARD` upgrade policy, authentication mode `API`, the public endpoint limited to the main network's `/32` (`TF_VAR_public_access_cidrs`, never committed), and the operator's Identity Center role mapped to `AmazonEKSClusterAdminPolicy`.
- **Add-ons:** the VPC CNI on EKS Pod Identity (role `rl-aws-eks-vpc-cni-test`), kube-proxy, the Pod Identity agent and CoreDNS.
- **Nodes:** the managed node group `rl-use1-sys`, two `t3.medium` nodes on Bottlerocket `1.72.0-6924331`, with the kubelet settings of the Kubernetes threat-model coverage in Bottlerocket's TOML settings, and the control container on with the SSM policy on the node role (`rl-aws-eks-node-test`) for the AVML check.
- **Charts:** Cilium 1.20.6 in chaining mode with WireGuard, and Falco (chart 9.2.2) with the modern eBPF driver in least-privileged mode.
- **Manifests applied by hand:** `manifests/kube-bench-job.yaml` and `manifests/falco-shell-test.yaml`.

Left out, since no criterion needs them and nothing outlives the sitting: the view and edit access entries and the EBS CSI driver.

Pending the operator, in the step 1.4 spec's [pending decisions on the spike's security settings](https://docs.russetleaf.dev/specs/phase-3/1.4-eks-cluster/#pending-decisions-2026-12-29-the-bottlerocket-spikes-security-settings), each built as its option A until answered:

- **Decision 1, audit logging:** none (option B would send the audit log to CloudWatch for a day).
- **Decision 2, the Secrets key:** EKS's default AWS owned key, no customer-managed key.
- **Decision 3, the VPC Block Public Access exclusion:** egress only, on the whole spike VPC, in russetleaf-aws (option B would put it on the NAT gateway's public subnet only).
- **Decision 4, VPC flow logs:** none on the spike VPC (option B would send a flow log of all traffic to a CloudWatch log group for a day).

Also **PENDING the operator:** the VPC CNI role's Pod Identity trust (`cluster.tf`) checks `aws:SourceOrgId` only, which is option B of the step 1.4 spec's decision 6; that decision was answered A (the session tags `eks-cluster-name`, `kubernetes-namespace` and `kubernetes-service-account` required as well) for the cluster's own Pod Identity roles, and named those roles only. Whether a spike role follows it is the same question as decision 3 of the step 1.6 spec's [pending decisions on the RDS IAM spike](https://docs.russetleaf.dev/specs/phase-3/1.6-database-and-cache/#pending-decisions-2026-12-29-the-rds-iam-spikes-access-to-the-secrets-key), for `spikes/rds-iam`; it is not recorded as accepted. It is briefed for this role as decision 5 of 5 of the step 1.4 spec's pending decisions on the spike's security settings ([russetleaf-docs #1079](https://github.com/russetleaf/russetleaf-docs/pull/1079)), recommended B.

Step 1.5 decision 3 is answered A (no SSM policy on Karpenter's node role), and step 1.4 decision 11 is answered B (no SSM policy on the managed node group's role day to day). The spike's node role keeps `AmazonSSMManagedInstanceCore` for its memory-capture (AVML) check only, and is destroyed with the spike. That exception is **PENDING the operator** in its own decision brief ("the SSM policy on the Bottlerocket spike's node role, for its AVML check", recommended A), which [russetleaf-docs #1127](https://github.com/russetleaf/russetleaf-docs/pull/1127) records as pending a brief of its own; the brief is written and waiting among the agents' ready briefs, and is not yet in the [step 1.4 spec](https://docs.russetleaf.dev/specs/phase-3/1.4-eks-cluster/). It is not decided.

## Running it

The [setup guide](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/setup/bottlerocket-spike/) is the hand-off, with every step's expected result; this section is the shape of its apply. From `spikes/bottlerocket`, with the profile `rl-aws-admin` signed in and `TF_VAR_state_passphrase`, `TF_VAR_aws_account_id`, `TF_VAR_organization_id` and `TF_VAR_public_access_cidrs` set as the guide's Part 1 sets them:

```bash
rel="$(aws ssm get-parameter --profile rl-aws-admin --region us-east-1 \
  --name /aws/service/bottlerocket/aws-k8s-1.37/x86_64/latest/image_version \
  --query Parameter.Value --output text)"
tofu init
tofu plan -var "bottlerocket_release_version=${rel}" -out=spike.tfplan
tofu show -json -plan=spike.tfplan > /dev/shm/bottlerocket-spike-plan.json
AWS_PROFILE=rl-aws-admin python3 ../../tools/check_plan.py /dev/shm/bottlerocket-spike-plan.json; rm -f /dev/shm/bottlerocket-spike-plan.json
```

A workstation apply uses a saved plan checked with `tools/check_plan.py` ([AGENTS.md](../../AGENTS.md#plans-and-applies)), as the [bootstrap README](../../bootstrap/README.md#running-it) sets out: the plan's JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. **Expected:** `0 problem(s)`; any problem is fixed before the apply. A policy unknown until the apply counts as a problem unless its address is named with `--allow-unknown <address>`, and each one so named is checked right after the apply, as the bootstrap README describes. Review the plan, then apply that saved plan and delete it:

```bash
tofu apply spike.tfplan
rm -f spike.tfplan
```

Any later change in the sitting (the guide's diagnostic retry of Falco, for example) goes through the same saved plan, check and apply.

## Destroying it

In the same sitting, from `spikes/bottlerocket`, with the same variables:

```bash
tofu plan -destroy -out=destroy.tfplan
tofu show -json -plan=destroy.tfplan > /dev/shm/bottlerocket-spike-destroy-plan.json
AWS_PROFILE=rl-aws-admin python3 ../../tools/check_plan.py /dev/shm/bottlerocket-spike-destroy-plan.json; rm -f /dev/shm/bottlerocket-spike-destroy-plan.json
```

The destroy plan passes no `bottlerocket_release_version`: a destroy does not use the release, the variable's default is valid, and `tofu output` can fail on a retry once the node group is gone. **Expected:** `0 problem(s)`, which holds by construction on a plan that only destroys, since `tools/check_plan.py` checks the resources a plan creates or updates; the review that counts is reading the plan: every resource is to be destroyed and none created. Then apply that saved plan, delete it, and look for anything left with the `Spike` tag:

```bash
tofu apply destroy.tfplan
rm -f destroy.tfplan
aws resourcegroupstaggingapi get-resources --profile rl-aws-admin --region us-east-1 \
  --tag-filters Key=Spike,Values=bottlerocket --query 'ResourceTagMappingList[].ResourceARN' --output text
```

**Expected:** the last command prints nothing once the NAT gateway's deletion finishes (it can take a few minutes; run it again until it prints nothing). The guide's Part 9 also checks each kind of resource and the three IAM roles by name, since the tagging API can list a deleted resource for a while. Then delete the local state, whose backup file still holds the state from before the destroy:

```bash
rm -f terraform.tfstate terraform.tfstate.backup
ls terraform.tfstate terraform.tfstate.backup
```

**Expected:** `ls` prints `ls: cannot access 'terraform.tfstate': No such file or directory` and the same line for `terraform.tfstate.backup`.

## State

Local (`terraform.tfstate` in this folder, ignored by Git) and encrypted with the passphrase of the other roots (`TF_VAR_state_passphrase`, from the Bitwarden item `OpenTofu russetleaf - state passphrase`), as the saved plans are. Both state files are deleted at the end of [Destroying it](#destroying-it).

CI checks this root's formatting (`tofu fmt -check -recursive` in the `opentofu-pr` workflow) and scans it with Checkov (`checkov -d .` in the `security` job of the `ci` workflow). CI does not validate or test it, since `opentofu-pr` validates only the root modules it lists and runs `tofu test` only in `modules/`; the tests run by hand, as [Tests](#tests) shows. CI never plans or applies it.

## Tests

```bash
tofu -chdir=spikes/bottlerocket init -backend=false
tofu -chdir=spikes/bottlerocket test
```

## Removal

The spike ends with the saved destroy plan, the check that nothing tagged `Spike=bottlerocket` is left and the deletion of the local state, as [Destroying it](#destroying-it) shows. Once the spike's result is recorded in the Phase 3 decision log, this folder is deleted in a pull request of its own.
