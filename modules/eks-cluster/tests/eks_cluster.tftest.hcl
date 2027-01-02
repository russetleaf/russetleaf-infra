# The EKS cluster module's settings, checked on a plan with mocked AWS and Helm
# providers, so the test needs no credentials (Phase 3 plan step 1.4)

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  # A mocked policy document would be a random string, which the IAM and KMS
  # resources refuse as JSON
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  # Mocked ARNs would be random strings, which the resources that take a role, key
  # or stream ARN refuse
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }

  mock_resource "aws_eks_cluster" {
    defaults = {
      arn                   = "arn:aws:eks:us-east-1:111111111111:cluster/rl-use1"
      certificate_authority = [{ data = "Y2VydGlmaWNhdGU=" }]
    }
  }

  mock_resource "aws_kinesis_firehose_delivery_stream" {
    defaults = {
      arn = "arn:aws:firehose:us-east-1:111111111111:deliverystream/mocked"
    }
  }
}

mock_provider "helm" {}

variables {
  private_subnet_ids     = ["subnet-aaaa", "subnet-bbbb", "subnet-cccc"]
  public_access_cidrs    = ["192.0.2.10/32"]
  organization_id        = "o-exampleorg1"
  key_administrator_arns = ["arn:aws:iam::111111111111:role/rl-key-custodian"]
  cluster_creator_arns   = ["arn:aws:iam::111111111111:role/rl-aws-github-demo-apply"]

  # node_role_ssm_managed_instance_core and node_control_container keep their
  # defaults (false and true): step 1.4 decision 11, answered B, 2026-12-31

  addon_versions = {
    pod_identity_agent = "v1.3.10-eksbuild.1"
    ebs_csi_driver     = "v1.58.0-eksbuild.1"
  }
  cluster_admin_principal_arns = ["arn:aws:iam::111111111111:role/rl-aws-github-demo-apply"]
  view_principal_arns          = ["arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_view"]
  log_archive_bucket_arn       = "arn:aws:s3:::rl-org-k8s-audit-abcd1234"
  alarm_topic_arns             = ["arn:aws:sns:us-east-1:111111111111:rl-aws-security"]
}

run "cluster" {
  command = plan

  assert {
    condition     = aws_eks_cluster.this.name == "rl-use1" && aws_eks_cluster.this.version == "1.37"
    error_message = "The cluster is rl-use1 on Kubernetes 1.37."
  }

  assert {
    condition     = aws_eks_cluster.this.upgrade_policy[0].support_type == "STANDARD"
    error_message = "The upgrade policy is STANDARD, never the API's default EXTENDED."
  }

  assert {
    condition     = aws_eks_cluster.this.access_config[0].authentication_mode == "API" && !aws_eks_cluster.this.access_config[0].bootstrap_cluster_creator_admin_permissions
    error_message = "Access entries only, and the creator's admin access off."
  }

  assert {
    condition     = aws_eks_cluster.this.vpc_config[0].endpoint_private_access && aws_eks_cluster.this.vpc_config[0].endpoint_public_access && toset(aws_eks_cluster.this.vpc_config[0].public_access_cidrs) == toset(["192.0.2.10/32"])
    error_message = "The public endpoint is limited to the given address, and private access is on."
  }

  assert {
    condition     = aws_eks_cluster.this.encryption_config[0].resources == toset(["secrets"])
    error_message = "Secrets are encrypted with the customer-managed key."
  }

  assert {
    condition     = toset(aws_eks_cluster.this.enabled_cluster_log_types) == toset(["audit"]) && aws_cloudwatch_log_group.cluster.retention_in_days == 1 && aws_cloudwatch_log_group.cluster.name == "/aws/eks/rl-use1/cluster"
    error_message = "Only the audit log, kept 1 day in CloudWatch."
  }

  assert {
    condition     = !aws_eks_cluster.this.bootstrap_self_managed_addons
    error_message = "No unmanaged add-ons: every add-on is an EKS add-on, pinned."
  }

  assert {
    condition     = aws_iam_role.cluster.name == "rl-aws-eks-cluster" && aws_iam_role.node.name == "rl-aws-eks-node" && aws_kms_alias.secrets.name == "alias/rl-aws-eks-secrets"
    error_message = "Names follow the step 1.4 spec."
  }

  assert {
    condition     = aws_kms_key.secrets.enable_key_rotation && aws_kms_key.secrets.deletion_window_in_days == 7
    error_message = "The Secrets key rotates and is deleted after the minimum waiting period."
  }
}

# Karpenter's EC2NodeClass (step 2.3) selects the nodes' security group by the tag
# karpenter.sh/discovery: rl-use1, the same tag modules/vpc-network sets on the
# private subnets
run "karpenter_discovery_tag" {
  command = plan

  assert {
    condition     = aws_ec2_tag.cluster_security_group_karpenter_discovery.key == "karpenter.sh/discovery" && aws_ec2_tag.cluster_security_group_karpenter_discovery.value == "rl-use1"
    error_message = "The cluster security group, which the nodes use, carries karpenter.sh/discovery with the cluster's name."
  }
}

run "node_group_al2023_fallback" {
  command = plan

  variables {
    node_os = "AL2023"
  }

  assert {
    condition     = aws_eks_node_group.system.node_group_name == "rl-use1-sys" && aws_eks_node_group.system.ami_type == "AL2023_x86_64_STANDARD" && aws_eks_node_group.system.instance_types == tolist(["t3.medium"])
    error_message = "Two t3.medium AL2023 nodes in rl-use1-sys."
  }

  assert {
    condition     = aws_eks_node_group.system.scaling_config[0].desired_size == 2 && aws_eks_node_group.system.scaling_config[0].min_size == 2
    error_message = "Two system nodes."
  }

  assert {
    condition     = aws_launch_template.node.metadata_options[0].http_tokens == "required" && aws_launch_template.node.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "IMDSv2 required with a hop limit of 1."
  }

  assert {
    condition     = aws_launch_template.node.private_dns_name_options[0].hostname_type == "resource-name"
    error_message = "Nodes are named by instance ID."
  }

  assert {
    condition     = length(aws_launch_template.node.block_device_mappings) == 1 && alltrue([for b in aws_launch_template.node.block_device_mappings : b.ebs[0].encrypted == "true" && b.ebs[0].volume_type == "gp3"])
    error_message = "One encrypted gp3 root volume on AL2023."
  }

  assert {
    condition     = aws_launch_template.node.image_id == null
    error_message = "No AMI in the launch template, so EKS merges the user data with its own."
  }

  assert {
    condition     = aws_eks_node_group.system.release_version != "1.72.0-6924331"
    error_message = "The Bottlerocket release pin does not apply to the AL2023 fallback."
  }

  assert {
    condition = alltrue([
      for s in ["Content-Type: application/node.eks.aws", "\n\"kind\": \"NodeConfig\"\n", "\"seccompDefault\": true", "\"podPidsLimit\": 4096", "\"memory.available\": \"300Mi\""] :
      strcontains(base64decode(aws_launch_template.node.user_data), s)
    ])
    error_message = "The AL2023 user data is a NodeConfig with seccompDefault, the PID limit and the eviction thresholds."
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.node)) == toset(["worker", "ecr_pull"])
    error_message = "The node role has the worker and ECR pull policies only: no CNI policy, and no SSM unless chosen."
  }
}

run "node_group_bottlerocket_by_default" {
  command = plan

  assert {
    condition     = aws_eks_node_group.system.ami_type == "BOTTLEROCKET_x86_64" && length(aws_launch_template.node.block_device_mappings) == 2
    error_message = "Bottlerocket by default (step 0.2 decision 5, B), with an OS volume and a data volume."
  }

  assert {
    condition     = alltrue([for b in aws_launch_template.node.block_device_mappings : b.ebs[0].encrypted == "true" && b.ebs[0].volume_type == "gp3"])
    error_message = "Both Bottlerocket volumes are encrypted gp3."
  }

  assert {
    condition     = !strcontains(base64decode(aws_launch_template.node.user_data), "NodeConfig")
    error_message = "Bottlerocket gets TOML settings, not a nodeadm NodeConfig."
  }

  assert {
    condition     = aws_eks_node_group.system.release_version == "1.72.0-6924331"
    error_message = "The Bottlerocket release is pinned."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.node.user_data), "[settings.host-containers.control]\nenabled = true")
    error_message = "The control container (the SSM agent) runs by default, so an SSM policy attached in an incident can reach the node (step 1.4 decision 11, B)."
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.node)) == toset(["worker", "ecr_pull"])
    error_message = "The node role has no SSM policy by default (step 1.4 decision 11, B)."
  }

  assert {
    condition = alltrue([
      for s in ["[settings.kubernetes]", "seccomp-default = true", "pod-pids-limit = 4096", "[settings.kubernetes.eviction-hard]", "\"memory.available\" = \"300Mi\""] :
      strcontains(base64decode(aws_launch_template.node.user_data), s)
    ])
    error_message = "The Bottlerocket user data sets seccomp-default, the PID limit and the eviction thresholds."
  }

}

run "node_role_with_ssm" {
  command = plan

  variables {
    node_role_ssm_managed_instance_core = true
  }

  assert {
    condition     = contains(keys(aws_iam_role_policy_attachment.node), "ssm")
    error_message = "The SSM policy is attached when chosen."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.node.user_data), "[settings.host-containers.control]\nenabled = true")
    error_message = "The control container (the SSM agent) runs when the node role has the SSM policy."
  }
}

# Step 1.4 decision 11, answered B: the control container is its own input, so it can
# be turned off without touching the node role's policies
run "control_container_off" {
  command = plan

  variables {
    node_control_container = false
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.node.user_data), "[settings.host-containers.control]\nenabled = false")
    error_message = "node_control_container = false turns the control container off."
  }

  assert {
    condition     = !contains(keys(aws_iam_role_policy_attachment.node), "ssm")
    error_message = "Turning the control container off attaches no SSM policy."
  }
}

# Step 1.4 decision 5, decided 2026-12-29: B. The creator's grant is limited to this
# account's callers and to requests made through EKS, the only form built
run "creator_grant_limited_to_account_and_eks" {
  command = plan

  assert {
    condition     = local.creator_grant_conditions == tomap({ "kms:CallerAccount" = "111111111111", "kms:ViaService" = "eks.us-east-1.amazonaws.com" })
    error_message = "The creator's grant is limited to this account and to EKS (step 1.4 decision 5, B)."
  }
}

run "refuses_no_cluster_creator" {
  command = plan

  variables {
    cluster_creator_arns = []
  }

  expect_failures = [var.cluster_creator_arns]
}

run "refuses_non_role_cluster_creator" {
  command = plan

  variables {
    cluster_creator_arns = ["arn:aws:iam::111111111111:user/someone"]
  }

  expect_failures = [var.cluster_creator_arns]
}

# Step 1.4 decision 6, decided 2026-12-29: A. Every Pod Identity role's trust requires
# the session tags of its own cluster, namespace and service account, with no input to
# turn them off
run "pod_identity_trust_session_tags" {
  command = plan

  assert {
    condition = local.pod_identity_trust_tags["aws-ebs-csi-driver"] == tomap({
      "aws:RequestTag/eks-cluster-name"           = "rl-use1"
      "aws:RequestTag/kubernetes-namespace"       = "kube-system"
      "aws:RequestTag/kubernetes-service-account" = "ebs-csi-controller-sa"
    })
    error_message = "The EBS CSI role is limited to rl-use1, kube-system and ebs-csi-controller-sa (step 1.4 decision 6, decided A)."
  }

  assert {
    condition = local.pod_identity_trust_tags["vpc-cni"] == tomap({
      "aws:RequestTag/eks-cluster-name"           = "rl-use1"
      "aws:RequestTag/kubernetes-namespace"       = "kube-system"
      "aws:RequestTag/kubernetes-service-account" = "aws-node"
    })
    error_message = "The VPC CNI role is limited to rl-use1, kube-system and aws-node (step 1.4 decision 6, decided A)."
  }

  assert {
    condition     = alltrue([for k, t in local.pod_identity_trust_tags : length(t) == 3 && contains(keys(local.pod_identity_addons), k)]) && length(local.pod_identity_trust_tags) == length(local.pod_identity_addons)
    error_message = "Every Pod Identity role, and only those, carries the three session-tag conditions."
  }
}

# Step 1.4 decision 7, decided 2026-12-29: C. The EBS CSI driver gets the cluster-scoped
# policy, and neither of the broader ones, with no input to choose another; the add-on
# is at v1.58.0 or later and tags its volumes with the cluster's name
run "ebs_csi_cluster_scoped_policy" {
  command = plan

  assert {
    condition     = aws_iam_role_policy_attachment.addon["aws-ebs-csi-driver"].policy_arn == "arn:aws:iam::aws:policy/AmazonEBSCSIDriverEKSClusterScopedPolicy"
    error_message = "The EBS CSI driver gets AmazonEBSCSIDriverEKSClusterScopedPolicy (step 1.4 decision 7, decided C)."
  }

  assert {
    condition = length([for k, a in aws_iam_role_policy_attachment.addon : k if contains([
      "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2",
      "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy",
    ], a.policy_arn)]) == 0
    error_message = "Neither AmazonEBSCSIDriverPolicy nor AmazonEBSCSIDriverPolicyV2 is attached: keeping the old policy would keep its broader permissions (step 1.4 decision 7, decided C)."
  }

  assert {
    condition     = jsondecode(aws_eks_addon.after_cilium["aws-ebs-csi-driver"].configuration_values).controller.k8sTagClusterId == "rl-use1"
    error_message = "The EBS CSI add-on sets controller.k8sTagClusterId to rl-use1 (step 1.4 decision 7, decided C)."
  }
}

run "refuses_ebs_csi_driver_before_v1_58" {
  command = plan

  variables {
    addon_versions = {
      pod_identity_agent = "v1.3.10-eksbuild.1"
      ebs_csi_driver     = "v1.57.1-eksbuild.1"
    }
  }

  expect_failures = [var.addon_versions]
}

run "accepts_ebs_csi_driver_v2" {
  command = plan

  variables {
    addon_versions = {
      pod_identity_agent = "v1.3.10-eksbuild.1"
      ebs_csi_driver     = "v2.0.0-eksbuild.1"
    }
  }
}

# Step 1.4 decision 8, decided 2026-12-29: A; AWS-managed encryption, with no input
run "audit_log_encryption_aws_managed" {
  command = plan

  assert {
    condition     = aws_kinesis_firehose_delivery_stream.audit.server_side_encryption[0].key_type == "AWS_OWNED_CMK" && aws_cloudwatch_log_group.cluster.kms_key_id == null
    error_message = "The audit log's copies use AWS-managed encryption (step 1.4 decision 8, decided A)."
  }
}

run "addons_and_pod_identity" {
  command = plan

  assert {
    condition     = toset(keys(aws_eks_addon.before_nodes)) == toset(["vpc-cni", "kube-proxy", "eks-pod-identity-agent"]) && toset(keys(aws_eks_addon.after_cilium)) == toset(["coredns", "aws-ebs-csi-driver"])
    error_message = "The five add-ons, split before the nodes and after Cilium."
  }

  assert {
    condition     = aws_eks_addon.before_nodes["vpc-cni"].addon_version == "v1.23.2-eksbuild.12" && aws_eks_addon.after_cilium["coredns"].addon_version == "v1.14.7-eksbuild.35" && aws_eks_addon.before_nodes["kube-proxy"].addon_version == "v1.37.0-eksbuild.51"
    error_message = "Add-on versions are pinned."
  }

  assert {
    condition     = jsondecode(aws_eks_addon.before_nodes["vpc-cni"].configuration_values).enableNetworkPolicy == "false"
    error_message = "The VPC CNI's own network policy enforcement is off."
  }

  assert {
    condition     = one(aws_eks_addon.before_nodes["vpc-cni"].pod_identity_association[*].service_account) == "aws-node" && one(aws_eks_addon.after_cilium["aws-ebs-csi-driver"].pod_identity_association[*].service_account) == "ebs-csi-controller-sa"
    error_message = "aws-node and the EBS CSI controller use Pod Identity."
  }

  assert {
    condition     = length(aws_eks_addon.before_nodes["kube-proxy"].pod_identity_association) == 0 && length(aws_eks_addon.after_cilium["coredns"].pod_identity_association) == 0
    error_message = "Add-ons that do not call AWS get no role."
  }

  assert {
    condition     = aws_iam_role.addon["vpc-cni"].name == "rl-aws-eks-vpc-cni" && aws_iam_role.addon["aws-ebs-csi-driver"].name == "rl-aws-eks-ebs-csi"
    error_message = "Pod Identity role names follow the step 1.4 spec."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.addon["vpc-cni"].policy_arn == "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
    error_message = "The CNI policy is on aws-node's role."
  }
}

run "cilium" {
  command = plan

  assert {
    condition     = helm_release.cilium.chart == "cilium" && helm_release.cilium.version == "1.20.6" && helm_release.cilium.namespace == "kube-system"
    error_message = "Cilium's chart, pinned, in kube-system."
  }

  assert {
    condition = (
      yamldecode(helm_release.cilium.values[0]).cni.chainingMode == "aws-cni" &&
      yamldecode(helm_release.cilium.values[0]).cni.exclusive == false &&
      yamldecode(helm_release.cilium.values[0]).enableIPv4Masquerade == false &&
      yamldecode(helm_release.cilium.values[0]).routingMode == "native"
    )
    error_message = "Cilium chains with the VPC CNI as the plan sets."
  }

  assert {
    condition     = yamldecode(helm_release.cilium.values[0]).encryption.type == "wireguard" && yamldecode(helm_release.cilium.values[0]).cni.enableRouteMTUForCNIChaining == true
    error_message = "WireGuard on, with the route MTU that CNI chaining needs."
  }

  assert {
    condition     = yamldecode(helm_release.cilium.values[0]).hubble.relay.enabled == true && yamldecode(helm_release.cilium.values[0]).prometheus.serviceMonitor.enabled == false
    error_message = "Hubble Relay on, ServiceMonitors off until step 2.4."
  }
}

run "cilium_without_wireguard" {
  command = plan

  variables {
    wireguard_enabled = false
  }

  assert {
    condition     = yamldecode(helm_release.cilium.values[0]).encryption.enabled == false && yamldecode(helm_release.cilium.values[0]).cni.enableRouteMTUForCNIChaining == false
    error_message = "WireGuard and its route MTU setting follow wireguard_enabled."
  }
}

run "access_entries" {
  command = plan

  assert {
    condition     = aws_eks_access_policy_association.this["arn:aws:iam::111111111111:role/rl-aws-github-demo-apply"].policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    error_message = "The apply role is cluster-admin."
  }

  assert {
    condition     = aws_eks_access_policy_association.this["arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_view"].policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
    error_message = "The view role gets the view policy."
  }

  assert {
    condition     = alltrue([for a in aws_eks_access_entry.this : a.type == "STANDARD"])
    error_message = "People and CI have STANDARD entries."
  }
}

run "audit_pipeline" {
  command = plan

  assert {
    condition     = aws_kinesis_firehose_delivery_stream.audit.name == "rl-aws-eks-audit" && aws_kinesis_firehose_delivery_stream.audit.extended_s3_configuration[0].bucket_arn == "arn:aws:s3:::rl-org-k8s-audit-abcd1234"
    error_message = "The audit log goes through Firehose rl-aws-eks-audit to the Log Archive bucket."
  }

  assert {
    condition     = startswith(aws_kinesis_firehose_delivery_stream.audit.extended_s3_configuration[0].prefix, "rl-aws/") && startswith(aws_kinesis_firehose_delivery_stream.audit.extended_s3_configuration[0].error_output_prefix, "rl-aws/")
    error_message = "Deliveries and errors stay under the site's prefix rl-aws/, which the bucket policy admits."
  }

  assert {
    condition     = aws_kinesis_firehose_delivery_stream.audit.server_side_encryption[0].enabled
    error_message = "The stream is encrypted at rest."
  }

  assert {
    condition     = aws_cloudwatch_log_subscription_filter.audit.filter_pattern == "" && aws_cloudwatch_log_subscription_filter.audit.log_group_name == "/aws/eks/rl-use1/cluster"
    error_message = "Every audit event is sent to Firehose."
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_log_metric_filter.audit)) == toset(["KubeWorkloadCreatedOutsideArgoCD", "KubeAdmissionWebhookChanged", "KubeTokenSecretCreated"]) && toset(keys(aws_cloudwatch_metric_alarm.audit)) == toset(keys(aws_cloudwatch_log_metric_filter.audit))
    error_message = "The three persistence filters, each with an alarm of the same name."
  }

  assert {
    condition     = alltrue([for f in aws_cloudwatch_log_metric_filter.audit : length(f.pattern) <= 1024])
    error_message = "Filter patterns fit CloudWatch's 1024-character limit."
  }

  assert {
    condition     = strcontains(aws_cloudwatch_log_metric_filter.audit["KubeWorkloadCreatedOutsideArgoCD"].pattern, "($.user.username != \"system:serviceaccount:argocd:argocd-application-controller\")") && strcontains(aws_cloudwatch_log_metric_filter.audit["KubeTokenSecretCreated"].pattern, "($.user.username = \"system:kube-controller-manager\")")
    error_message = "The filters follow the on-premises rules' identities."
  }

  assert {
    condition     = alltrue([for a in aws_cloudwatch_metric_alarm.audit : a.alarm_actions == toset(["arn:aws:sns:us-east-1:111111111111:rl-aws-security"]) && a.threshold == 0])
    error_message = "Each alarm notifies the security topic on the first match."
  }
}

run "refuses_open_endpoint" {
  command = plan

  variables {
    public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.public_access_cidrs]
}

run "refuses_unknown_node_os" {
  command = plan

  variables {
    node_os = "AL2"
  }

  expect_failures = [var.node_os]
}

run "refuses_principal_in_two_levels" {
  command = plan

  variables {
    view_principal_arns = ["arn:aws:iam::111111111111:role/rl-aws-github-demo-apply"]
  }

  expect_failures = [var.cluster_admin_principal_arns]
}
