# envs/aws: the aws.russetleaf.dev demo stack

The part of aws.russetleaf.dev that exists only during a demo, in russetleaf-aws: created by the `demo-up` workflow and destroyed by `demo-down` after every demo ([ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/)). [Phase 3 step 1.3](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-13-network-envsaws) adds the network, step 1.4 the EKS cluster, step 1.5 Karpenter and step 1.8 Argo CD; the databases and caches and the application's resources join it in steps 1.6 and 1.7. The always-on edge is `envs/aws-edge`. The steps' specs are `docs/specs/phase-3/1.3-network.md`, `1.4-eks-cluster.md`, `1.5-karpenter-infrastructure.md` and `1.8-argo-cd-on-eks.md` in russetleaf-docs.

## Files

- `versions.tf`: the OpenTofu and provider versions (AWS, Helm, Kubernetes and HTTP), the S3 backend under the key `envs/aws/terraform.tfstate`, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). The providers' exact versions are pinned by `.terraform.lock.hcl`.
- `providers.tf`: the AWS provider, limited to russetleaf-aws, with the default tags `Project`, `Site=aws`, `Env=prod`, `Stack=demo` and `ManagedBy`; the demo apply role may create only resources tagged `Stack=demo`, and `demo-down`'s leftovers check finds anything a destroy missed by that tag. The Helm and Kubernetes providers reach the cluster's API with a token from `aws eks get-token` under the same AWS credentials, so no kubeconfig is written.
- `network.tf`: the demo VPC through the module [`vpc-network`](../../modules/vpc-network/README.md): `rl-use1-vpc` on `10.30.0.0/16` across `us-east-1a`, `-b` and `-c`, a public and a private subnet in each with the Load Balancer Controller's and Karpenter's tags, three zonal NAT gateways `rl-use1-nat-a` to `-c` (spec decision 1, decided B), the S3 gateway endpoint and the interface endpoints, the default security group with no rules, flow logs at a 60-second interval (decision 6, decided B) and Resolver query logs to Log Archive, and DNS Firewall: the allow-list, rules for AWS's managed malware and botnet lists above it (decision 5, decided C; whether they block in the first demo is pending, as "Alert first, then block" says), fail closed (decision 2), `NODATA` for a blocked lookup (decision 3), and no mutation protection on the association (decision 4).
- `eks.tf`: the EKS cluster `rl-use1` through the module [`eks-cluster`](../../modules/eks-cluster/README.md) (step 1.4): a managed node group with Karpenter and Cilium in chaining mode (step 1.4 decision 1, decided B); no node pool for WordPress here, since its dedicated NodePool `rl-use1-web` is in `russetleaf-gitops` (decision 2, C as built, pending; its record is on an unmerged docs branch); Bottlerocket nodes; and `AmazonSSMManagedInstanceCore` off the node role (step 1.5 decision 3, A as built, pending; its record is on an unmerged docs branch). The CI apply role `rl-aws-github-demo-apply` is a cluster admin, and as the cluster's creator it gets `kms:CreateGrant` and `kms:DescribeKey` on the Secrets key, limited by `kms:CallerAccount` and `kms:ViaService` `eks.us-east-1.amazonaws.com` (decision 5, decided B on 2026-12-29). Decisions 3 (GuardDuty EKS Protection, A) and 4 (Runtime Monitoring, B, off) are decided, in `envs/security`. Decisions 6 (A), 7 (C) and 8 (A) were decided on 2026-12-29 and are the modules' inputs or built-in settings; decision 7's cluster-scoped policy is built in `russetleaf-infra` #156, and until that stack is merged this branch keeps `ebs_csi_driver_policy`'s V2 default. Decisions 9 and 10 are pending the operator, each an input whose default is the spec's recommendation, labelled pending: decision 9 as `eks_wireguard_enabled` (on: A, subject to the spike), and decision 10, who administers the Secrets key, as `eks_key_administrator_arns`, with no default and no role added by the root.
- `karpenter.tf`: Karpenter's IAM roles, instance profile, access entry and interruption queue through the module [`eks-karpenter`](../../modules/eks-karpenter/README.md) (step 1.5; decision 2 decided A; decision 3, A as built, pending, its record on an unmerged docs branch; step 1.4 decision 6 decided A, the module's default; decision 4 as the module's input, defaulting to its recommendation, pending), and the Karpenter Helm release `karpenter` in `kube-system`: chart v1.16.0 from `public.ecr.aws`, the version whose reference policy the module copies, with two replicas on the system node group.
- `argocd.tf`: Argo CD through the module [`eks-argocd`](../../modules/eks-argocd/README.md) (step 1.8), with `russetleaf-gitops`'s on-premises values and its AWS overlay read at a pinned commit (`gitops_values_ref`).
- `dns-allowed-domains.txt`: the allow-list, one name per line, so every addition is reviewed in a pull request.
- `outputs.tf`: the VPC, subnet and endpoint security group IDs; the cluster's name; the audit log's Firehose role, for `envs/security`'s audit bucket policy; Karpenter's instance profile, node role and queue, for step 2.3; and the Argo CD chart version.
- `aws.auto.tfvars.example`: the variables kept out of Git: the account ID, the Organization ID, the two Log Archive buckets, the IDs of AWS's managed domain lists, the main network's address for the API endpoint, the security alarm topic, the permission-set roles mapped to the cluster, the Secrets key's custodians, and the two add-on versions AWS publishes only through its API. Copy it to `aws.auto.tfvars`, which Git ignores, and fill it in.
- `.envrc`: the S3 backend's profile and KMS key, and the state passphrase from Secrets Manager, as the [bootstrap README](../../bootstrap/README.md#state) describes.
- `tests/`: `tofu test` with mocked AWS, Helm, Kubernetes and HTTP providers, which needs no credentials, cluster or network.

## Alert first, then block

The first demo runs DNS Firewall's catch-all rule in `ALERT` mode (`dns_firewall_mode`). The managed malware and botnet list rules take the same mode as built, but whether they alert in the first demo or block from it is pending the operator: the step 1.3 spec's [pending decision on the managed-list rules in the first demo](https://docs.russetleaf.dev/specs/phase-3/1.3-network/#pending-decision-2026-12-29-the-managed-list-rules-in-the-first-demo), whose option B is what is built; option A would make them block always. The Resolver query logs in Log Archive record every lookup with the firewall's action, so any name the stack needs that `dns-allowed-domains.txt` lacks shows as an alert. Once a demo shows none, a pull request changes `dns_firewall_mode`'s default to `BLOCK`, from which a lookup outside the list gets `NODATA`.

## Before the first apply

- NAT egress is blocked until the step 1.3 spec's [pending decision on the VPC Block Public Access exclusions](https://docs.russetleaf.dev/specs/phase-3/1.3-network/#pending-decision-2026-12-29-the-vpc-block-public-access-exclusions) is answered and its exclusions are built: the organization's declarative policy sets VPC Block Public Access to `block_bidirectional`, and this root creates no exclusion, so the NAT gateways cannot reach the internet and the nodes' egress fails.
- `envs/security` is applied first, so the Log Archive bucket `rl-org-network-logs-<suffix>` and its policy exist before the flow logs and query logging are created here.
- The default VPCs of russetleaf-aws are removed once, in every enabled Region, with `scripts/aws/delete-default-vpcs.sh`, as for the other accounts; OpenTofu does not manage them in a stack destroyed after every demo.
- The Pod Identity agent's and the EBS CSI driver's versions (`eks_addon_versions`) are read with `aws eks describe-addon-versions --kubernetes-version 1.37 --addon-name <name>` and committed as the variable's default.
- `envs/security`'s Kubernetes audit bucket policy admits this root's output `eks_audit_firehose_role_arn` under the prefix `rl-aws/`, and the Slack token secret `rl/aws/argocd/slack-token` exists (step 1.7).
- `gitops_values_ref` in `argocd.tf` names a commit on `russetleaf-gitops`'s `main` that has `platform/argocd/overlays/aws/values.yaml`: `russetleaf-gitops` #75 merges first, then a pull request here moves the ref from #75's head to its merge commit.
- Step 1.4 decision 10 is answered, so `eks_key_administrator_arns` names the custodians that let `demo-down` schedule the Secrets key's deletion.
- `demo-up` and `demo-down` need the variables of `aws.auto.tfvars.example` as `TF_VAR_<name>` from the `apply` environment's secrets, since the account ID stays out of the public repo; the minimal workflows do not pass them yet.

## Order of the apply

One apply builds the network, the cluster and its node group, Cilium, the add-ons that start after it, Karpenter and Argo CD, in that order (`depends_on` on the modules), so every pod starts under Cilium on the system nodes. The Helm and Kubernetes providers are configured from the cluster's outputs, which are unknown until the cluster exists; the releases and Argo CD's namespace are created through them later in the same apply.

## State

The state is in the S3 bucket that `bootstrap/` created in russetleaf-shared-services, under the key `envs/aws/terraform.tfstate`, with the backend set up on the workstation as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`). OpenTofu refuses to write the state, or a saved plan, unencrypted (`enforced = true`).

## Running it

`demo-up` applies and `demo-down` destroys this root module with `rl-aws-github-demo-apply`, each approved in the `apply` environment; it is never applied on a merge. Nothing here has been applied. Locally, only the checks run, with no credentials:

```bash
tofu init -backend=false
tofu validate
tofu test
```
