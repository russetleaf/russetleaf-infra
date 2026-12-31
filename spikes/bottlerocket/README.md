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

## State

Local and encrypted with the passphrase of the other roots (`TF_VAR_state_passphrase`, from the Bitwarden item `OpenTofu russetleaf - state passphrase`). CI validates and tests this root with mocked providers and never plans or applies it.

## Tests

```bash
tofu -chdir=spikes/bottlerocket init -backend=false
tofu -chdir=spikes/bottlerocket test
```

## Removal

The guide ends with `tofu destroy` and a check that nothing tagged `Spike=bottlerocket` is left. Once the spike's result is recorded in the Phase 3 decision log, this folder is deleted in a pull request of its own.
