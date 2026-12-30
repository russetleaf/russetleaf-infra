# The demo stack's root module, checked on a plan with mocked AWS, Helm, Kubernetes
# and HTTP providers, so the test needs no credentials, no cluster, no network, no
# state and no passphrase (Phase 3 steps 1.3, 1.4, 1.5 and 1.8). The modules' own
# settings are checked by their tests; this checks what the root adds: the allow-list
# read from dns-allowed-domains.txt, how the modules are wired to each other, the
# answered decisions the root sets, the pending ones it leaves as inputs, the Karpenter
# Helm release, the outputs later steps read, and the variables that come from outside
# the repo. The IDs and ARNs below are made up.

mock_provider "aws" {
  # A mocked Region would be a random string; the endpoint service names are built
  # from it
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "888888888888"
    }
  }

  # A mocked policy document would be a random string, which the IAM, KMS and SQS
  # resources refuse as JSON
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  # Mocked ARNs would be random strings, which the resources that take a role, key,
  # queue or stream ARN refuse
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::888888888888:role/mocked"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:888888888888:key/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id = "lt-0123456789abcdef0"
    }
  }

  mock_resource "aws_eks_cluster" {
    defaults = {
      arn                   = "arn:aws:eks:us-east-1:888888888888:cluster/rl-use1"
      endpoint              = "https://0123456789ABCDEF.gr7.us-east-1.eks.amazonaws.com"
      certificate_authority = [{ data = "Y2VydGlmaWNhdGU=" }]
    }
  }

  mock_resource "aws_kinesis_firehose_delivery_stream" {
    defaults = {
      arn = "arn:aws:firehose:us-east-1:888888888888:deliverystream/mocked"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::888888888888:policy/mocked"
    }
  }

  mock_resource "aws_sqs_queue" {
    defaults = {
      arn = "arn:aws:sqs:us-east-1:888888888888:rl-aws-karpenter-interruption"
    }
  }
}

mock_provider "helm" {}

mock_provider "kubernetes" {}

mock_provider "http" {}

variables {
  state_passphrase       = "0123456789012345678901234567890123456789012345678901234567890123"
  aws_account_id         = "888888888888"
  log_archive_bucket_arn = "arn:aws:s3:::rl-org-network-logs-abcd1234"
  dns_firewall_managed_threat_list_ids = {
    AWSManagedDomainsMalwareDomainList       = "rslvr-fdl-malware000000000"
    AWSManagedDomainsBotnetCommandandControl = "rslvr-fdl-botnet0000000000"
  }

  organization_id           = "o-exampleorg1"
  eks_public_access_cidrs   = ["192.0.2.10/32"]
  k8s_audit_bucket_arn      = "arn:aws:s3:::rl-org-k8s-audit-abcd1234"
  security_alarm_topic_arns = ["arn:aws:sns:us-east-1:888888888888:rl-aws-security"]
  eks_addon_versions = {
    pod_identity_agent = "v1.3.10-eksbuild.1"
    ebs_csi_driver     = "v1.55.0-eksbuild.1"
  }
  eks_view_principal_arns          = ["arn:aws:iam::888888888888:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_rl-view_0123456789abcdef"]
  eks_edit_principal_arns          = ["arn:aws:iam::888888888888:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_rl-edit_0123456789abcdef"]
  eks_cluster_admin_principal_arns = ["arn:aws:iam::888888888888:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_rl-admin_0123456789abcdef"]
  eks_key_administrator_arns       = ["arn:aws:iam::888888888888:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_rl-admin_0123456789abcdef"]
}

# The values files come from russetleaf-gitops; the mocked HTTP provider answers 200
# with a small values file, so the postcondition on the fetch passes without a network
override_data {
  target = data.http.gitops_values["onprem"]
  values = {
    status_code   = 200
    response_body = "notifications:\n  secret:\n    create: false\n"
  }
}

override_data {
  target = data.http.gitops_values["aws"]
  values = {
    status_code   = 200
    response_body = "global:\n  domain: localhost:8080\n"
  }
}

# The mocked provider returns the names AWS gives its managed domain lists, so the
# module's check that each ID is the list it is meant to be passes
override_data {
  target = module.network.data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsMalwareDomainList"]
  values = {
    name = "AWSManagedDomainsMalwareDomainList"
  }
}

override_data {
  target = module.network.data.aws_route53_resolver_firewall_domain_list.managed["AWSManagedDomainsBotnetCommandandControl"]
  values = {
    name = "AWSManagedDomainsBotnetCommandandControl"
  }
}

run "network" {
  command = plan

  assert {
    condition     = module.network.vpc_cidr_block == "10.30.0.0/16" && length(module.network.private_subnet_ids) == 3 && length(module.network.public_subnet_ids) == 3
    error_message = "The demo VPC is 10.30.0.0/16 with a public and a private subnet in each of three zones (step 1.3 spec, Addressing)."
  }

  assert {
    condition     = length(module.network.nat_gateway_ids) == 3
    error_message = "Three zonal NAT gateways (step 1.3 decision 1, B)."
  }

  assert {
    condition     = length(output.private_subnet_ids) == 3 && length(output.public_subnet_ids) == 3 && output.vpc_id == module.network.vpc_id
    error_message = "The root passes the network's IDs on for the later steps."
  }
}

run "allow_list_file" {
  command = plan

  assert {
    condition     = length(local.dns_allowed_domains) == 17 && contains(local.dns_allowed_domains, "ghcr.io.") && contains(local.dns_allowed_domains, "*.us-east-1.amazonaws.com.")
    error_message = "The allow-list file's 17 names are read, comments and blank lines skipped."
  }

  assert {
    condition     = alltrue([for d in local.dns_allowed_domains : endswith(d, ".") && !startswith(d, "#") && trimspace(d) == d])
    error_message = "Every name is trimmed and ends with a dot; no comment is read as a name."
  }

  assert {
    condition     = length(distinct(local.dns_allowed_domains)) == length(local.dns_allowed_domains)
    error_message = "No name is listed twice."
  }
}

run "alert_mode_first" {
  command = plan

  assert {
    condition     = var.dns_firewall_mode == "ALERT"
    error_message = "The first demo runs DNS Firewall in ALERT mode (plan step 1.3); BLOCK follows once the query logs show the list is complete."
  }
}

run "block_mode" {
  command = plan

  variables {
    dns_firewall_mode = "BLOCK"
  }

  assert {
    condition     = var.dns_firewall_mode == "BLOCK"
    error_message = "BLOCK is accepted."
  }
}

run "bad_mode" {
  command = plan

  variables {
    dns_firewall_mode = "DROP"
  }

  expect_failures = [var.dns_firewall_mode]
}

run "bad_bucket" {
  command = plan

  variables {
    log_archive_bucket_arn = "rl-org-network-logs-abcd1234"
  }

  expect_failures = [var.log_archive_bucket_arn]
}

run "eks_cluster" {
  command = plan

  assert {
    condition     = module.eks.cluster_name == "rl-use1"
    error_message = "The cluster is rl-use1 (naming convention; step 1.4 spec)."
  }

  assert {
    condition     = output.eks_cluster_name == "rl-use1"
    error_message = "The root passes the cluster's name on, for demo-up's kubeconfig and the later steps."
  }

  assert {
    condition     = local.eks_cluster_admin_principal_arns[0] == "arn:aws:iam::888888888888:role/rl-aws-github-demo-apply" && contains(local.eks_cluster_admin_principal_arns, var.eks_cluster_admin_principal_arns[0])
    error_message = "The CI apply role, which installs Cilium, Karpenter and Argo CD in the same apply, is a cluster admin, with the cluster-admin permission set's role (step 1.4 spec, Access entries)."
  }

  assert {
    condition     = local.eks_key_administrator_arns == tolist(var.eks_key_administrator_arns) && !contains(local.eks_key_administrator_arns, "arn:aws:iam::888888888888:role/rl-aws-github-demo-apply")
    error_message = "The Secrets key's administrators are the input only; the root adds no CI apply role, which is pending step 1.4 decision 10."
  }

  assert {
    condition     = local.eks_audit_expected_users == ["arn:aws:sts::*:assumed-role/rl-aws-github-demo-apply/*"]
    error_message = "The apply role's sessions are expected to create workloads and webhooks, so the persistence alarms do not fire on every demo-up."
  }
}

run "answered_decisions" {
  command = plan

  assert {
    condition     = local.eks_node_role_ssm_managed_instance_core == false
    error_message = "AmazonSSMManagedInstanceCore stays off the managed node group's role, as off Karpenter's (pending: whether step 1.5 decision 3's answer (A) also covers the managed node group is an open question to the operator)."
  }

  assert {
    condition     = local.karpenter_version == "1.16.0"
    error_message = "Karpenter is pinned at v1.16.0, the version whose reference policy modules/eks-karpenter copies (I1-167)."
  }
}

# Step 1.4 decision 5, decided 2026-12-29: B. The CI apply role is the cluster's
# creator, whose grant on the Secrets key modules/eks-cluster limits through EKS
run "cluster_creator_is_the_apply_role" {
  command = plan

  assert {
    condition     = local.eks_cluster_creator_arns == ["arn:aws:iam::${var.aws_account_id}:role/rl-aws-github-demo-apply"]
    error_message = "The cluster's creator, given the grant on the Secrets key, is the CI apply role only (step 1.4 decision 5, B)."
  }
}

run "pending_decisions_default_to_recommendations" {
  command = plan

  assert {
    condition     = var.eks_wireguard_enabled == true
    error_message = "WireGuard defaults to step 1.4 decision 9's recommendation (A, subject to the spike), pending the operator."
  }
}

run "refuses_missing_key_administrators" {
  command = plan

  variables {
    eks_key_administrator_arns = []
  }

  expect_failures = [var.eks_key_administrator_arns]
}

run "karpenter" {
  command = plan

  assert {
    condition     = helm_release.karpenter.repository == "oci://public.ecr.aws/karpenter" && helm_release.karpenter.chart == "karpenter" && helm_release.karpenter.version == "1.16.0"
    error_message = "The Karpenter chart comes from public.ecr.aws, pinned at v1.16.0 (I1-167)."
  }

  assert {
    condition     = helm_release.karpenter.name == "karpenter" && helm_release.karpenter.namespace == "kube-system"
    error_message = "The release is karpenter in kube-system, the service account the Pod Identity association names."
  }

  assert {
    condition     = yamldecode(helm_release.karpenter.values[0]).settings.clusterName == "rl-use1"
    error_message = "settings.clusterName is the cluster's name."
  }

  assert {
    condition     = yamldecode(helm_release.karpenter.values[0]).replicas == 2
    error_message = "Two replicas (step 1.5 spec, Helm release)."
  }

  assert {
    condition     = yamldecode(helm_release.karpenter.values[0]).nodeSelector["eks.amazonaws.com/nodegroup"] == "rl-use1-sys"
    error_message = "Karpenter runs on the system node group only, never on nodes it launches."
  }

  assert {
    condition     = yamldecode(helm_release.karpenter.values[0]).serviceAccount.name == "karpenter"
    error_message = "The service account is karpenter, the one the Pod Identity association names."
  }
}

run "argocd" {
  command = plan

  assert {
    condition     = length(local.argocd_values) == 2 && local.argocd_values[0] == data.http.gitops_values["onprem"].response_body && local.argocd_values[1] == data.http.gitops_values["aws"].response_body
    error_message = "Argo CD gets the on-premises values, then the AWS overlay on top (step 1.8 spec)."
  }

  assert {
    condition     = can(regex("^[0-9a-f]{40}$", local.gitops_values_ref))
    error_message = "The values are read at a pinned commit of russetleaf-gitops."
  }
}

run "bad_public_access" {
  command = plan

  variables {
    eks_public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.eks_public_access_cidrs]
}

run "bad_audit_bucket" {
  command = plan

  variables {
    k8s_audit_bucket_arn = "arn:aws:s3:::rl-org-network-logs-abcd1234"
  }

  expect_failures = [var.k8s_audit_bucket_arn]
}
