# The Bottlerocket spike's settings, checked on a plan with mocked AWS and Helm
# providers, so the test needs no credentials and creates nothing (Phase 3 step 1.4).

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1b", "us-east-1a"]
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
      arn        = "arn:aws:sts::111111111111:assumed-role/AWSReservedSSO_admin_0123456789abcdef/operator"
    }
  }

  mock_data "aws_iam_session_context" {
    defaults = {
      issuer_arn = "arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_admin_0123456789abcdef"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mocked"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }

  mock_resource "aws_eks_cluster" {
    defaults = {
      arn                   = "arn:aws:eks:us-east-1:111111111111:cluster/rl-use1"
      endpoint              = "https://example.eks.amazonaws.com"
      certificate_authority = [{ data = "Y2VydGlmaWNhdGU=" }]
    }
  }
}

mock_provider "helm" {}

variables {
  state_passphrase    = "a-test-passphrase-of-enough-length"
  aws_account_id      = "111111111111"
  organization_id     = "o-exampleorg1"
  public_access_cidrs = ["192.0.2.10/32"]
}

run "bottlerocket_nodes" {
  command = plan

  assert {
    condition     = aws_eks_node_group.system.ami_type == "BOTTLEROCKET_x86_64"
    error_message = "The node group runs Bottlerocket."
  }

  assert {
    condition     = aws_eks_node_group.system.release_version == "1.72.0-6924331"
    error_message = "The Bottlerocket release is pinned."
  }

  assert {
    condition     = aws_eks_node_group.system.node_group_name == "rl-use1-sys"
    error_message = "The node group is rl-use1-sys, as the step 1.4 spec names it."
  }

  assert {
    condition     = aws_eks_node_group.system.scaling_config[0].desired_size == 2
    error_message = "Two nodes by default, for the connectivity test between nodes and the WireGuard peer."
  }

  assert {
    condition     = aws_eks_node_group.system.instance_types == tolist(["t3.medium"])
    error_message = "The nodes are t3.medium, as the step 1.4 spec sets."
  }

  assert {
    condition     = length(regexall("seccomp-default = true", local.bottlerocket_user_data)) == 1
    error_message = "The TOML settings turn on seccompDefault."
  }

  assert {
    condition     = length(regexall("pod-pids-limit = 4096", local.bottlerocket_user_data)) == 1
    error_message = "The TOML settings set the per-pod PID limit."
  }

  assert {
    condition     = length(regexall("\"memory.available\" = \"300Mi\"", local.bottlerocket_user_data)) == 1
    error_message = "The TOML settings set the hard eviction thresholds."
  }

  assert {
    condition     = length(regexall("\\[settings.host-containers.admin\\]\nenabled = false", local.bottlerocket_user_data)) == 1
    error_message = "The admin container is off at boot; the guide enables it for the AVML check only."
  }

  assert {
    condition     = aws_launch_template.node.metadata_options[0].http_tokens == "required" && aws_launch_template.node.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "IMDSv2 is required with a hop limit of 1."
  }

  assert {
    condition     = alltrue([for b in aws_launch_template.node.block_device_mappings : b.ebs[0].encrypted == "true" && b.ebs[0].volume_type == "gp3"])
    error_message = "Every node volume is encrypted gp3."
  }

  assert {
    condition     = alltrue([for t in aws_launch_template.node.tag_specifications : t.tags["Project"] == "russetleaf" && t.tags["Site"] == "aws" && t.tags["Env"] == "staging"])
    error_message = "Instances, volumes and interfaces carry the tag policy's values."
  }
}

run "cluster" {
  command = plan

  assert {
    condition     = aws_eks_cluster.this.name == "rl-use1" && aws_eks_cluster.this.version == "1.37"
    error_message = "The cluster is rl-use1 on Kubernetes 1.37."
  }

  assert {
    condition     = aws_eks_cluster.this.upgrade_policy[0].support_type == "STANDARD"
    error_message = "The cluster can never run at the extended-support price."
  }

  assert {
    condition     = aws_eks_cluster.this.access_config[0].authentication_mode == "API" && aws_eks_cluster.this.access_config[0].bootstrap_cluster_creator_admin_permissions == false
    error_message = "Access entries only, and no implicit admin for the creator."
  }

  assert {
    condition     = aws_eks_cluster.this.vpc_config[0].public_access_cidrs == toset(["192.0.2.10/32"]) && aws_eks_cluster.this.vpc_config[0].endpoint_private_access
    error_message = "The public endpoint admits only the given /32; private access is on."
  }

  assert {
    condition     = aws_eks_access_entry.operator.principal_arn == "arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_admin_0123456789abcdef"
    error_message = "The access entry maps the operator's Identity Center role, not the session."
  }

  assert {
    condition     = jsondecode(aws_eks_addon.vpc_cni.configuration_values).enableNetworkPolicy == "false"
    error_message = "The VPC CNI's own network policy enforcement is off; Cilium enforces policies."
  }

  assert {
    condition     = one([for a in aws_eks_addon.vpc_cni.pod_identity_association : a.service_account]) == "aws-node"
    error_message = "aws-node takes its AWS permissions through Pod Identity."
  }

  assert {
    condition     = aws_vpc_block_public_access_exclusion.egress.internet_gateway_exclusion_mode == "allow-egress"
    error_message = "The VPC is excluded from Block Public Access for egress only."
  }

  assert {
    condition     = aws_subnet.public.map_public_ip_on_launch == false
    error_message = "Nothing in the public subnet gets a public address by default."
  }
}

run "cilium_and_falco" {
  command = plan

  assert {
    condition     = yamldecode(helm_release.cilium.values[0]).cni.chainingMode == "aws-cni" && yamldecode(helm_release.cilium.values[0]).cni.exclusive == false
    error_message = "Cilium runs in chaining mode with the VPC CNI."
  }

  assert {
    condition     = yamldecode(helm_release.cilium.values[0]).encryption.enabled && yamldecode(helm_release.cilium.values[0]).cni.enableRouteMTUForCNIChaining
    error_message = "WireGuard is on with the MTU setting Cilium asks for under chaining."
  }

  assert {
    condition     = yamldecode(helm_release.falco.values[0]).driver.kind == "modern_ebpf" && yamldecode(helm_release.falco.values[0]).driver.modernEbpf.leastPrivileged
    error_message = "Falco uses the modern eBPF driver in least-privileged mode."
  }

  assert {
    condition     = helm_release.falco.version == "9.2.2"
    error_message = "The falco chart is the version the Phase 1 step 7.1 spec pins."
  }
}

run "refuses_open_endpoint" {
  command = plan

  variables {
    public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.public_access_cidrs]
}
