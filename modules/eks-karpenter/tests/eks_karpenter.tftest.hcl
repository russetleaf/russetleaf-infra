# The Karpenter module's settings, checked on a plan with no AWS credentials (Phase 3
# plan step 1.5). The AWS provider is real but never calls AWS: the policy documents
# are rendered locally, so their statements can be checked, and the two data sources
# that would call AWS are overridden.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "111111111111"
  }
}

override_data {
  target = data.aws_region.current
  values = {
    region = "us-east-1"
  }
}

variables {
  cluster_name    = "rl-use1"
  organization_id = "o-exampleorg1"
}

run "names" {
  command = plan

  assert {
    condition     = aws_iam_role.controller.name == "rl-aws-karpenter-controller" && aws_iam_role.node.name == "rl-aws-karpenter-node" && aws_iam_instance_profile.node.name == "rl-aws-karpenter-node" && aws_sqs_queue.interruption.name == "rl-aws-karpenter-interruption"
    error_message = "Names follow the step 1.5 spec."
  }

  assert {
    condition     = toset([for r in aws_cloudwatch_event_rule.interruption : r.name]) == toset(["rl-aws-karpenter-spot-interruption", "rl-aws-karpenter-scheduled-change", "rl-aws-karpenter-instance-state"])
    error_message = "By default, one rule for each of Karpenter's documented queue events (step 1.5 decision 2, A), named rl-aws-karpenter-<event>."
  }

  assert {
    condition     = !contains(keys(aws_cloudwatch_event_rule.interruption), "rebalance") && length(aws_cloudwatch_event_target.interruption) == 3
    error_message = "No rebalance rule by default, and each of the three rules targets the queue (step 1.5 decision 2, A)."
  }
}

run "controller_through_pod_identity" {
  command = plan

  assert {
    condition     = aws_eks_pod_identity_association.controller.namespace == "kube-system" && aws_eks_pod_identity_association.controller.service_account == "karpenter" && aws_eks_pod_identity_association.controller.cluster_name == "rl-use1"
    error_message = "The controller's role is associated with kube-system/karpenter."
  }

  assert {
    condition = (
      jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Principal.Service == "pods.eks.amazonaws.com" &&
      jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Condition.StringEquals["aws:SourceOrgId"] == "o-exampleorg1"
    )
    error_message = "The controller role trusts Pod Identity within the Organization only."
  }

  assert {
    condition = (
      jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Condition.StringEquals["aws:RequestTag/eks-cluster-name"] == "rl-use1" &&
      jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Condition.StringEquals["aws:RequestTag/kubernetes-namespace"] == "kube-system" &&
      jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Condition.StringEquals["aws:RequestTag/kubernetes-service-account"] == "karpenter"
    )
    error_message = "By default the trust requires kube-system/karpenter on rl-use1 (step 1.4 decision 6, decided 2026-12-29: A)."
  }

  assert {
    condition     = length(aws_iam_policy.controller) == 6 && alltrue([for p in aws_iam_policy.controller : startswith(p.name, "rl-aws-karpenter-controller-")])
    error_message = "The reference's six policies, attached to the controller."
  }
}

run "controller_trust_org_only" {
  command = plan

  variables {
    pod_identity_trust_session_tags = false
  }

  assert {
    condition     = keys(jsondecode(data.aws_iam_policy_document.controller_trust.json).Statement[0].Condition.StringEquals) == ["aws:SourceOrgId"]
    error_message = "Option B of step 1.4 decision 6 trusts by aws:SourceOrgId only."
  }
}

# Step 1.5 decision 4, pending: the default is the recommendation, A
run "no_instance_profile_writes_by_default" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.iam_integration.json).Statement :
      length(setintersection(toset(flatten([s.Action])), toset(["iam:CreateInstanceProfile", "iam:TagInstanceProfile", "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile", "iam:DeleteInstanceProfile"]))) == 0
    ])
    error_message = "By default the controller has no instance-profile write action (step 1.5 decision 4, pending; recommendation A)."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.resource_discovery.json).Statement :
      s.Sid == "AllowInstanceProfileReadActions"
    ])
    error_message = "iam:GetInstanceProfile stays, read-only."
  }
}

run "instance_profile_writes_kept" {
  command = plan

  variables {
    controller_instance_profile_write = true
  }

  assert {
    condition     = toset([for s in jsondecode(data.aws_iam_policy_document.iam_integration.json).Statement : s.Sid]) == toset(["AllowPassingInstanceRole", "AllowScopedInstanceProfileCreationActions", "AllowScopedInstanceProfileTagActions", "AllowScopedInstanceProfileActions"])
    error_message = "Option B keeps the reference policy's three instance-profile statements."
  }
}

run "controller_scoped_to_cluster" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.node_lifecycle.json).Statement :
      contains(["AllowScopedEC2InstanceAccessActions", "AllowCapacityReservationTargetForModification", "AllowReplaceRootVolumeResources"], s.Sid) || can(s.Condition.StringEquals["aws:RequestTag/kubernetes.io/cluster/rl-use1"]) || can(s.Condition.StringEquals["aws:ResourceTag/kubernetes.io/cluster/rl-use1"])
    ])
    error_message = "Every statement that creates, tags or deletes instances is limited by the cluster's tag."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.node_lifecycle.json).Statement :
      s.Sid == "AllowScopedDeletion" && s.Condition.StringEquals["aws:ResourceTag/kubernetes.io/cluster/rl-use1"] == "owned"
    ])
    error_message = "Instances are terminated only when they carry the cluster's tag."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.iam_integration.json).Statement :
      s.Sid == "AllowPassingInstanceRole" && s.Action == "iam:PassRole" && s.Resource == "arn:aws:iam::111111111111:role/rl-aws-karpenter-node" && s.Condition.StringEquals["iam:PassedToService"] == "ec2.amazonaws.com"
    ])
    error_message = "iam:PassRole is for the node role, to EC2 only."
  }

  assert {
    condition     = jsondecode(data.aws_iam_policy_document.eks_integration.json).Statement[0].Resource == "arn:aws:eks:us-east-1:111111111111:cluster/rl-use1"
    error_message = "eks:DescribeCluster on this cluster only."
  }
}

run "node_role" {
  command = plan

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.node)) == toset(["worker", "ecr_pull"])
    error_message = "The node role has the worker and ECR pull policies by default: no CNI policy, and no SSM: step 1.5 decision 3, answered A 2026-12-29 (record pending the operator's PR, docs branch agent/p3-1.5-d3-ssm-decided)."
  }

  assert {
    condition     = aws_eks_access_entry.node.type == "EC2_LINUX" && aws_eks_access_entry.node.cluster_name == "rl-use1"
    error_message = "Karpenter's nodes join through an EC2_LINUX access entry."
  }

  assert {
    condition     = output.node_ami_family == "Bottlerocket"
    error_message = "Karpenter's nodes are Bottlerocket by default (step 0.2 decision 5, B)."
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
}

run "queue" {
  command = plan

  assert {
    condition     = aws_sqs_queue.interruption.sqs_managed_sse_enabled && aws_sqs_queue.interruption.message_retention_seconds == 300
    error_message = "The queue is encrypted and keeps messages 300 seconds, as the reference."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.queue.json).Statement :
      s.Effect == "Deny" && s.Condition.Bool["aws:SecureTransport"] == "false"
    ])
    error_message = "The queue refuses requests without TLS."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(data.aws_iam_policy_document.queue.json).Statement :
      s.Effect == "Allow" && toset(s.Principal.Service) == toset(["events.amazonaws.com", "sqs.amazonaws.com"]) && s.Action == "sqs:SendMessage"
    ])
    error_message = "Only EventBridge and SQS may send to the queue."
  }

  assert {
    condition     = jsondecode(aws_cloudwatch_event_rule.interruption["scheduled-change"].event_pattern).source == ["aws.health"] && jsondecode(aws_cloudwatch_event_rule.interruption["spot-interruption"].event_pattern)["detail-type"] == ["EC2 Spot Instance Interruption Warning"]
    error_message = "The event patterns are the reference's."
  }
}

run "events_override" {
  command = plan

  variables {
    interruption_events = ["spot-interruption", "rebalance", "instance-state"]
  }

  assert {
    condition     = contains(keys(aws_cloudwatch_event_rule.interruption), "rebalance") && !contains(keys(aws_cloudwatch_event_rule.interruption), "scheduled-change")
    error_message = "The rules follow interruption_events when a caller overrides the default."
  }
}

run "refuses_unknown_event" {
  command = plan

  variables {
    interruption_events = ["spot-interruption", "everything"]
  }

  expect_failures = [var.interruption_events]
}
