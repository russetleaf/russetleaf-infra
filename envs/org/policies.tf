# Management policies (ADR 1019, by its Update of 2026-12-08): the declarative policy
# for EC2, the AI services opt-out and the tag policy. Unlike SCPs and RCPs, these
# apply to the management account too when attached to the root, so they are
# attached to the Policy Staging OU first and tested in the policy test account, as
# the SCPs and RCPs are. The chat applications policy follows in step 2.0b, once
# Amazon Q Developer in chat applications is connected to the Slack workspace and
# the workspace's ID can be read from its console.

locals {
  management_policies = {
    # IMDSv2 required and enforced (hop limit 2, AWS's minimum with required tokens;
    # the EKS nodes set 1 in their launch template), new public AMI sharing and all
    # public snapshot access blocked (AWS offers only block_new_sharing for AMIs),
    # the serial console off, and VPC Block Public Access in both directions, which
    # also cuts off every account's default VPCs. Accounts may create exclusions for
    # the VPCs or subnets that need the internet (Phase 3's load balancer and NAT
    # gateways), each in that account's own code and alerted on (step 7.15)
    # (decision log, 2026-12-08). AWS's syntax page contradicts itself, so each
    # attribute was tested with a throwaway policy, created and deleted at once, on
    # 2026-12-08: AWS accepts internet_gateway_block, not internet_gateway, and the
    # instance metadata block only with all four of http_tokens,
    # http_put_response_hop_limit, http_endpoint and instance_metadata_tags
    # (http_tokens_enforced is optional). The metadata endpoint stays on, as instance
    # roles need it; instance tags stay out of the metadata, which nothing reads.
    declarative_ec2 = {
      name        = "DeclarativeEC2"
      description = "IMDSv2 enforced, public AMI and snapshot sharing blocked, serial console off, VPC public access blocked"
      type        = "DECLARATIVE_POLICY_EC2"
      file        = "declarative-ec2.json"
    }
    # AWS's example 1: every AI service opted out, including those added later
    ai_services_opt_out = {
      name        = "AIServicesOptOut"
      description = "Opts every account out of AI services storing or using content to improve models"
      type        = "AISERVICES_OPT_OUT_POLICY"
      file        = "ai-services-opt-out.json"
    }
    # The tag keys' case and the allowed values of Project, Site and Env, enforced on
    # EC2 resources; missing tags reported (a tag policy does not flag untagged
    # resources; the Checkov custom policies require the tags in the code)
    tags = {
      name        = "Tags"
      description = "The project's tag keys and allowed values"
      type        = "TAG_POLICY"
      file        = "tag-policy.json"
    }
  }
}

resource "aws_organizations_policy" "management" {
  for_each = local.management_policies

  name        = each.value.name
  description = each.value.description
  type        = each.value.type
  content     = jsonencode(jsondecode(file("${path.module}/policies/${each.value.file}")))

  depends_on = [aws_organizations_organization.this]
}

resource "aws_organizations_policy_attachment" "management_policy_staging" {
  for_each = aws_organizations_policy.management

  policy_id = each.value.id
  target_id = aws_organizations_organizational_unit.this["policy_staging"].id
}
