# The `eks-cluster` module

The EKS cluster of aws.russetleaf.dev, built to the [step 1.4 spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.4-eks-cluster.md) of the Phase 3 plan:

- **The cluster** `rl-use1`: Kubernetes 1.37 with the `STANDARD` upgrade policy, Secrets encrypted with the key `alias/rl-aws-eks-secrets`, the public endpoint limited to the main network's address with private access on, authentication mode `API` with the creator's admin access off, the access entries of [ADR 1033](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1033-identity-and-access/), and Karpenter's discovery tag `karpenter.sh/discovery: rl-use1` on the cluster security group that the nodes use, for step 2.3's `EC2NodeClass`.
- **The managed node group** `rl-use1-sys`: two `t3.medium` nodes, IMDSv2 with a hop limit of 1, encrypted gp3 volumes, nodes named by instance ID, and the kubelet settings of [ADR 1034](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1034-kubernetes-threat-model-coverage/). The node operating system is Bottlerocket by default (step 0.2 decision 5, answered B, pending a spike at the start of step 1.4); `node_os = "AL2023"` is the fallback. The node role `rl-aws-eks-node` carries `AmazonEKSWorkerNodePolicy` and `AmazonEC2ContainerRegistryPullOnly`, and no SSM policy by default.
- **The add-ons**, each pinned: the VPC CNI (its own network policies off), kube-proxy and the Pod Identity agent before the nodes; CoreDNS and the EBS CSI driver after Cilium. The VPC CNI and the EBS CSI controller use EKS Pod Identity, each with its own role, whose trust requires `aws:SourceOrgId` and the session tags of its own workload: `eks-cluster-name` (`rl-use1`), `kubernetes-namespace` (`kube-system`) and `kubernetes-service-account` (spec decision 6, decided 2026-12-29: A). The EBS CSI role gets `AmazonEBSCSIDriverEKSClusterScopedPolicy`, and never `AmazonEBSCSIDriverPolicy` or `AmazonEBSCSIDriverPolicyV2`; the add-on is at v1.58.0 or later with `controller.k8sTagClusterId` set to `rl-use1` (spec decision 7, decided 2026-12-29: C).
- **Cilium** in chaining mode with the VPC CNI ([ADR 3003](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3003-cilium-chaining-on-eks/)), with Hubble and Hubble Relay, installed by the Helm provider and then managed by Argo CD. WireGuard encryption between nodes is pending the operator (spec decision 9, cryptography): `wireguard_enabled` defaults to on, the spec's recommendation A, subject to the spike, until the operator answers.
- **The audit log**: CloudWatch Logs for 1 day, a subscription filter to Firehose `rl-aws-eks-audit`, delivered to the Log Archive Kubernetes audit bucket under `rl-aws/`, with three metric filters and alarms for the persistence alerts. The log group and the stream keep AWS-managed encryption (CloudWatch Logs' own keys and a Firehose AWS-owned key), with no input to choose a customer-managed key (spec decision 8, decided 2026-12-29: A): both are transit copies kept a day at most, and the record is the year-long copy under Log Archive's encryption and Object Lock.

The root module configures the Helm provider with the cluster's endpoint and supplies `public_access_cidrs`, `organization_id` and the account's role ARNs from outside the repo. Isolated pods or a dedicated node pool for WordPress (step 1.4 spec decision 2, decided 2026-12-29: C: a dedicated node pool, which is GitOps-side) are not in the module. The managed node group's role carries no `AmazonSSMManagedInstanceCore` day to day (`node_role_ssm_managed_instance_core`, default `false`), and Bottlerocket's control container, which runs the SSM agent, stays on (`node_control_container`, default `true`), so step 5.1c's detached policy, attached only in an incident through the break-glass permission set, can reach a system node (step 1.4 decision 11, decided 2026-12-31: B, [step 1.4 spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.4-eks-cluster.md#decisions); the same rule as step 1.5 decision 3, answered A on 2026-12-31, for Karpenter's node role). GuardDuty (decision 3, decided A, and decision 4, decided B; both in `envs/security`) is not in the module either. The principals that call `CreateCluster` (`cluster_creator_arns`, the CI apply role `rl-aws-github-demo-apply`) get `kms:CreateGrant` and `kms:DescribeKey` on the Secrets key, limited by `kms:CallerAccount` and by `kms:ViaService` `eks.<region>.amazonaws.com` (decision 5, decided 2026-12-29: B); if the first apply shows that the grant does not come through EKS, option A, without the `kms:ViaService` condition, is the fallback. Three decisions are still pending the operator in the module: WireGuard (decision 9, cryptography), an input whose default is the spec's recommendation, labeled pending in its description (`wireguard_enabled`, on: recommendation A, subject to the spike); who administers the Secrets key (`key_administrator_arns`), and whether the CI apply role is among them (decision 10); and which S3 actions the Firehose role grants ([pending decision on the Firehose role's S3 actions](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.4-eks-cluster.md#pending-decision-2026-12-29-the-firehose-roles-s3-actions)), marked pending in `audit.tf` on the statements `BucketLocation` and `WriteUnderSitePrefix`, which grant five actions until the operator answers; recommendation C adds `s3:PutObjectAcl`. The tests (`tests/`) run with mocked providers in CI's `static` job.

The inputs and outputs below are generated by `terraform-docs` in pre-commit.

<!-- vale off -->
<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.75 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | ~> 3.3 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.75 |
| <a name="provider_helm"></a> [helm](#provider\_helm) | ~> 3.3 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_log_group.cluster](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_log_metric_filter.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_subscription_filter.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_subscription_filter) | resource |
| [aws_cloudwatch_metric_alarm.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_ec2_tag.cluster_security_group_karpenter_discovery](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ec2_tag) | resource |
| [aws_eks_access_entry.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_access_entry) | resource |
| [aws_eks_access_policy_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_access_policy_association) | resource |
| [aws_eks_addon.after_cilium](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_addon) | resource |
| [aws_eks_addon.before_nodes](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_addon) | resource |
| [aws_eks_cluster.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_cluster) | resource |
| [aws_eks_node_group.system](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eks_node_group) | resource |
| [aws_iam_role.addon](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.cluster](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.firehose](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.node](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy.firehose](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy) | resource |
| [aws_iam_role_policy_attachment.addon](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.cluster](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.node](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_kinesis_firehose_delivery_stream.audit](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kinesis_firehose_delivery_stream) | resource |
| [aws_kms_alias.secrets](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_alias) | resource |
| [aws_kms_key.secrets](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/kms_key) | resource |
| [aws_launch_template.node](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/launch_template) | resource |
| [helm_release.cilium](https://registry.terraform.io/providers/hashicorp/helm/latest/docs/resources/release) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.cluster_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.firehose](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.firehose_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.logs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.logs_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.node_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.pod_identity_trust](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.secrets_key](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_addon_versions"></a> [addon\_versions](#input\_addon\_versions) | The pinned EKS add-on versions. The defaults are AWS's latest for Kubernetes 1.37, read on 2026-12-29 from the add-ons' pages; the Pod Identity agent and the EBS CSI driver have no default, since AWS publishes their versions only through `aws eks describe-addon-versions`, read when the root module is built. The EBS CSI driver is at least v1.58.0, the first to tag volumes for AmazonEBSCSIDriverEKSClusterScopedPolicy (step 1.4 spec, decision 7, decided C). | <pre>object({<br/>    vpc_cni            = optional(string, "v1.23.2-eksbuild.12")<br/>    coredns            = optional(string, "v1.14.7-eksbuild.35")<br/>    kube_proxy         = optional(string, "v1.37.0-eksbuild.51")<br/>    pod_identity_agent = string<br/>    ebs_csi_driver     = string<br/>  })</pre> | n/a | yes |
| <a name="input_alarm_topic_arns"></a> [alarm\_topic\_arns](#input\_alarm\_topic\_arns) | The SNS topics the persistence alarms notify: the alerting module's security topic (step 1.7). | `list(string)` | n/a | yes |
| <a name="input_audit_expected_users"></a> [audit\_expected\_users](#input\_audit\_expected\_users) | More Kubernetes usernames, wildcards allowed, expected to create workloads or change admission webhooks: the CI apply role's session (arn:aws:sts::*:assumed-role/<role>/*), which installs Cilium and Karpenter. | `list(string)` | `[]` | no |
| <a name="input_audit_metric_namespace"></a> [audit\_metric\_namespace](#input\_audit\_metric\_namespace) | The CloudWatch metric namespace of the audit-log metric filters. | `string` | `"RussetLeaf/EKSAudit"` | no |
| <a name="input_bottlerocket_release_version"></a> [bottlerocket\_release\_version](#input\_bottlerocket\_release\_version) | The pinned Bottlerocket AMI release of the managed node group when node\_os is BOTTLEROCKET (<version>-<commit>; Bottlerocket v1.72.0, commit 6924331, the latest release on 2026-12-29). Confirmed against `aws ssm get-parameter --name /aws/service/bottlerocket/aws-k8s-1.37/x86_64/latest/image_version` when the root module is built. | `string` | `"1.72.0-6924331"` | no |
| <a name="input_cilium_version"></a> [cilium\_version](#input\_cilium\_version) | The Cilium Helm chart version (the latest stable release on 2026-12-29). | `string` | `"1.20.6"` | no |
| <a name="input_cluster_admin_principal_arns"></a> [cluster\_admin\_principal\_arns](#input\_cluster\_admin\_principal\_arns) | IAM roles mapped to AmazonEKSClusterAdminPolicy at cluster scope: the cluster-admin permission set's role and the CI apply role (step 1.4 spec, "Access entries"). | `list(string)` | n/a | yes |
| <a name="input_cluster_creator_arns"></a> [cluster\_creator\_arns](#input\_cluster\_creator\_arns) | The principals that call CreateCluster (the CI apply role), given kms:CreateGrant and kms:DescribeKey on the Secrets key as AWS requires, limited by kms:CallerAccount and kms:ViaService eks.<region>.amazonaws.com (decision 5 of the step 1.4 spec, decided 2026-12-29: B; kms.tf). | `list(string)` | n/a | yes |
| <a name="input_edit_principal_arns"></a> [edit\_principal\_arns](#input\_edit\_principal\_arns) | IAM roles mapped to AmazonEKSEditPolicy at cluster scope: the edit permission set's role (identity and access). | `list(string)` | `[]` | no |
| <a name="input_eviction_hard"></a> [eviction\_hard](#input\_eviction\_hard) | The kubelet's hard eviction thresholds (the Kubernetes threat-model coverage), the same as on premises. | `map(string)` | <pre>{<br/>  "imagefs.available": "15%",<br/>  "memory.available": "300Mi",<br/>  "nodefs.available": "10%",<br/>  "nodefs.inodesFree": "5%"<br/>}</pre> | no |
| <a name="input_key_administrator_arns"></a> [key\_administrator\_arns](#input\_key\_administrator\_arns) | The key custodians, who administer the Secrets key but never use it: IAM roles, never the account root. Whether the CI apply role, whose destroy at demo-down schedules the key's deletion, is one of them is pending the operator (decision 10 of the step 1.4 spec). | `list(string)` | n/a | yes |
| <a name="input_kubernetes_version"></a> [kubernetes\_version](#input\_kubernetes\_version) | The cluster's Kubernetes minor version: the latest in EKS standard support, as AWS recommends (1.37 on 2026-12-29, standard support until December 1, 2027). | `string` | `"1.37"` | no |
| <a name="input_log_archive_bucket_arn"></a> [log\_archive\_bucket\_arn](#input\_log\_archive\_bucket\_arn) | The Log Archive account's Kubernetes audit bucket (envs/security, k8s-audit.tf), whose policy admits this module's Firehose role under the prefix rl-<site>/. | `string` | n/a | yes |
| <a name="input_node_control_container"></a> [node\_control\_container](#input\_node\_control\_container) | Whether Bottlerocket's control container, which runs the SSM agent, is enabled on the managed node group's nodes (settings.host-containers.control.enabled). On by default: step 1.4 decision 11 (answered B, 2026-12-31) keeps the agent present, unregistered until an SSM policy is attached in an incident. Ignored when node\_os is AL2023. | `bool` | `true` | no |
| <a name="input_node_count"></a> [node\_count](#input\_node\_count) | The managed node group's node count; the group may grow by one during an update. | `number` | `2` | no |
| <a name="input_node_instance_types"></a> [node\_instance\_types](#input\_node\_instance\_types) | The managed node group's instance types. | `list(string)` | <pre>[<br/>  "t3.medium"<br/>]</pre> | no |
| <a name="input_node_os"></a> [node\_os](#input\_node\_os) | The managed node group's operating system: BOTTLEROCKET (decision 5 of the step 0.2 spec, answered B: Bottlerocket, pending a spike at the start of step 1.4) or AL2023, the documented fallback if the spike fails. | `string` | `"BOTTLEROCKET"` | no |
| <a name="input_node_role_ssm_managed_instance_core"></a> [node\_role\_ssm\_managed\_instance\_core](#input\_node\_role\_ssm\_managed\_instance\_core) | Whether the node role carries AmazonSSMManagedInstanceCore. Off by default: step 1.4 decision 11 (answered B, 2026-12-31) attaches no SSM policy day to day; step 5.1c's detached policy is attached only in an incident, through the break-glass permission set. | `bool` | `false` | no |
| <a name="input_node_volume_size"></a> [node\_volume\_size](#input\_node\_volume\_size) | The size in GiB of each node's container volume (AL2023's root volume, Bottlerocket's data volume). | `number` | `20` | no |
| <a name="input_organization_id"></a> [organization\_id](#input\_organization\_id) | The AWS Organization's ID, the aws:SourceOrgId condition in the Pod Identity roles' trust. Supplied by the root module (for example from data.aws\_organizations\_organization), never committed. | `string` | n/a | yes |
| <a name="input_pod_pids_limit"></a> [pod\_pids\_limit](#input\_pod\_pids\_limit) | The kubelet's per-pod PID limit (the Kubernetes threat-model coverage), the same as on premises. | `number` | `4096` | no |
| <a name="input_private_subnet_ids"></a> [private\_subnet\_ids](#input\_private\_subnet\_ids) | The private subnets of modules/network, for the cluster's network interfaces and the nodes. | `list(string)` | n/a | yes |
| <a name="input_public_access_cidrs"></a> [public\_access\_cidrs](#input\_public\_access\_cidrs) | The addresses allowed to reach the public API endpoint: the main network's address as a /32. Supplied at plan and apply time from outside the repo and never committed (step 1.4 spec, "Endpoint"). | `list(string)` | n/a | yes |
| <a name="input_site"></a> [site](#input\_site) | The site's code, the scope of the IAM roles, the Secrets key alias and the Firehose stream (rl-<site>-eks-<purpose>), and the audit log's prefix in the Log Archive bucket (rl-<site>/). | `string` | `"aws"` | no |
| <a name="input_site_code"></a> [site\_code](#input\_site\_code) | The Region's site code from the naming convention: the cluster is rl-<site\_code> and its managed node group rl-<site\_code>-sys (naming convention). | `string` | `"use1"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for every resource that takes them. | `map(string)` | `{}` | no |
| <a name="input_view_principal_arns"></a> [view\_principal\_arns](#input\_view\_principal\_arns) | IAM roles mapped to AmazonEKSViewPolicy at cluster scope: the view permission set's role (identity and access). | `list(string)` | `[]` | no |
| <a name="input_wireguard_enabled"></a> [wireguard\_enabled](#input\_wireguard\_enabled) | PENDING the operator, decision 9 of the step 1.4 spec (cryptography); the default is pending, recommendation A, subject to the spike. Whether Cilium encrypts traffic between nodes with WireGuard. | `bool` | `true` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_audit_firehose_role_arn"></a> [audit\_firehose\_role\_arn](#output\_audit\_firehose\_role\_arn) | The Firehose role that writes the audit log, for the Log Archive bucket's policy in envs/security. |
| <a name="output_audit_stream_arn"></a> [audit\_stream\_arn](#output\_audit\_stream\_arn) | The audit log's Firehose stream. |
| <a name="output_cluster_arn"></a> [cluster\_arn](#output\_cluster\_arn) | The cluster's ARN. |
| <a name="output_cluster_certificate_authority_data"></a> [cluster\_certificate\_authority\_data](#output\_cluster\_certificate\_authority\_data) | The cluster's CA certificate, base64-encoded. |
| <a name="output_cluster_endpoint"></a> [cluster\_endpoint](#output\_cluster\_endpoint) | The API server's endpoint, for the root module's Helm and Kubernetes providers. |
| <a name="output_cluster_name"></a> [cluster\_name](#output\_cluster\_name) | The cluster's name. |
| <a name="output_cluster_security_group_id"></a> [cluster\_security\_group\_id](#output\_cluster\_security\_group\_id) | The security group EKS created for the cluster, which the managed nodes use. |
| <a name="output_node_role_arn"></a> [node\_role\_arn](#output\_node\_role\_arn) | The managed node group's role. |
| <a name="output_secrets_key_arn"></a> [secrets\_key\_arn](#output\_secrets\_key\_arn) | The Secrets key's ARN. |
<!-- END_TF_DOCS -->
<!-- vale on -->
