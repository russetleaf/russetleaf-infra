# The `vpc-network` module

The aws.russetleaf.dev network ([Phase 3 plan](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/) step 1.3): a VPC across three Availability Zones with a public and a private subnet in each, an Internet Gateway, a NAT Gateway with its own Elastic IP in each zone's public subnet, each private route table using its own zone's gateway (the step 1.3 spec's decision 1, answered B), the default security group with no rules, an S3 gateway endpoint, interface endpoints with private DNS for STS, SQS and Secrets Manager (an EKS Auth endpoint, for EKS Pod Identity from private subnets, is built only when `eks-auth` is added to `interface_endpoint_services`, off by default while the step 1.3 spec's pending decision 6 of 10 is open), VPC flow logs and Route 53 Resolver query logs delivered to the Log Archive account's bucket, Route 53 Resolver DNS Firewall with AWS's managed malware and botnet domain lists matched first (in the catch-all rule's mode until pending decision 1 of 10 is answered, below), then an allow-list, and the rest in `ALERT` or `BLOCK` mode (`dns_firewall_mode`; [ADR 1017](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1017-intrusion-detection-and-prevention/)), and the subnet tags by which the AWS Load Balancer Controller and Karpenter find the subnets. Its tests (`tests/`) run with a mocked provider in CI's `static` job.

The Log Archive bucket's policy, in the Log Archive account, must allow the log delivery service to write the flow logs and the query logs from the account this module runs in; the module creates no IAM role for them.

The VPC ignores changes to its `DemoStartedAt` and `ForensicHold` tags, which the demo workflow and the incident runbook set outside OpenTofu. DNS Firewall fails closed (`dns_firewall_fail_open = false`) and answers a blocked lookup with `NODATA` (`dns_firewall_block_response = "NODATA"`), and the rule group's association has no mutation protection (`dns_firewall_mutation_protection = false`), as the operator decided (decisions 2, 3 and 4 of the [step 1.3 spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.3-network.md), each answered A). Two rules above the allow-list block AWS's managed lists `AWSManagedDomainsMalwareDomainList` and `AWSManagedDomainsBotnetCommandandControl` (`rl-aws-dns-block-malware` and `rl-aws-dns-block-botnet`, `dns_firewall_block_managed_threat_lists = true`), so a known-malicious name is blocked even under the allow-list's wildcards (decision 5, answered C). Whether they block from the first demo or alert in it first is pending the operator (the spec's pending decision 1 of 10 of 2026-12-29, recommended B); until it is answered they take the catch-all rule's mode, `ALERT` for the first demo, as AWS advises for a new managed list. The AWS provider reads a domain list only by its ID, so the root module passes the two lists' IDs in the Region in `dns_firewall_managed_threat_list_ids`, keyed by name, found with `aws route53resolver list-firewall-domain-lists`, and the plan stops if an ID is not the list of that name. The flow logs aggregate at 60 seconds (`flow_log_aggregation_seconds = 60`, decision 6, answered B). The module is named `vpc-network`, by the naming standard's `modules/<kind>-<purpose>` form (decision 7, answered A). All seven of the spec's decisions are answered. Ten build decisions raised since (2026-12-29 and 2026-12-30) are pending the operator; three are about this module: the managed-list rules' first-demo mode (1 of 10), the VPC Block Public Access exclusions (4 of 10, below) and the EKS Auth interface endpoint (6 of 10). The other seven are about the Log Archive bucket the logs go to, in `envs/security`, and one of them, its layout (7 of 10), would give this module a second bucket ARN if the flow logs and query logs each get their own bucket. The default VPCs of the account are not removed here but once per enabled Region with `scripts/aws/delete-default-vpcs.sh`, since this VPC is destroyed after every demo.

**Known gap: no VPC Block Public Access exclusion.** The organization's declarative policy for EC2 sets VPC Block Public Access to `block_bidirectional` in every account, with exclusions allowed but created only in the account's own code ([ADR 1019](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1019-aws-multi-account-sra/)). Under it AWS blocks "All inbound and outbound traffic" of a NAT gateway and of an internet-facing Application Load Balancer whose subnet has no exclusion ([VPC BPA basics](https://docs.aws.amazon.com/vpc/latest/userguide/security-vpc-bpa-basics.html)), so as built the module's NAT gateways give the private subnets no internet egress. Which subnets get an exclusion, and whether bidirectional or egress-only, is pending the operator (the [step 1.3 spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/1.3-network.md)'s pending decision 4 of 10 of 2026-12-29 on the VPC Block Public Access exclusions, recommended A: a bidirectional exclusion on each public subnet). The module creates no exclusion until it is answered, and must not be applied for a demo before then.

The inputs and outputs below are generated by `terraform-docs` in pre-commit.

<!-- vale off -->
<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.13.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.75 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.75 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_default_security_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/default_security_group) | resource |
| [aws_eip.nat](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/eip) | resource |
| [aws_flow_log.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/flow_log) | resource |
| [aws_internet_gateway.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway) | resource |
| [aws_nat_gateway.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/nat_gateway) | resource |
| [aws_route.private_nat](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route) | resource |
| [aws_route.public_internet](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route) | resource |
| [aws_route53_resolver_firewall_config.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_config) | resource |
| [aws_route53_resolver_firewall_domain_list.all](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_domain_list) | resource |
| [aws_route53_resolver_firewall_domain_list.allowed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_domain_list) | resource |
| [aws_route53_resolver_firewall_rule.allow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_rule) | resource |
| [aws_route53_resolver_firewall_rule.managed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_rule) | resource |
| [aws_route53_resolver_firewall_rule.others](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_rule) | resource |
| [aws_route53_resolver_firewall_rule_group.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_rule_group) | resource |
| [aws_route53_resolver_firewall_rule_group_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_firewall_rule_group_association) | resource |
| [aws_route53_resolver_query_log_config.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_query_log_config) | resource |
| [aws_route53_resolver_query_log_config_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_query_log_config_association) | resource |
| [aws_route_table.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table) | resource |
| [aws_route_table_association.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_route_table_association.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association) | resource |
| [aws_security_group.endpoints](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_subnet.private](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_subnet.public](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet) | resource |
| [aws_vpc.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc) | resource |
| [aws_vpc_endpoint.interface](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_vpc_endpoint.s3](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_endpoint) | resource |
| [aws_vpc_security_group_ingress_rule.endpoints_https](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_route53_resolver_firewall_domain_list.managed](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/route53_resolver_firewall_domain_list) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_availability_zones"></a> [availability\_zones](#input\_availability\_zones) | The three Availability Zones the subnets go in, in order a, b, c. | `list(string)` | <pre>[<br/>  "us-east-1a",<br/>  "us-east-1b",<br/>  "us-east-1c"<br/>]</pre> | no |
| <a name="input_cidr_block"></a> [cidr\_block](#input\_cidr\_block) | The VPC's IPv4 range, outside the on-premises ranges. On a /16, each private subnet takes a /20 from the start of the range (room for the VPC CNI's pod addresses) and each public subnet a /24 right after them. | `string` | `"10.30.0.0/16"` | no |
| <a name="input_cluster_name"></a> [cluster\_name](#input\_cluster\_name) | The EKS cluster whose Load Balancer Controller and Karpenter discover the subnets, named by the naming convention. | `string` | `"rl-use1"` | no |
| <a name="input_dns_firewall_allowed_domains"></a> [dns\_firewall\_allowed\_domains](#input\_dns\_firewall\_allowed\_domains) | The domains the stack may look up (plan step 1.3), by exact name except where a service's names are not fixed: the Region's AWS endpoints, the few global AWS endpoints the stack calls, the instances' internal names, GitHub and GHCR, Google sign-in, Slack and the heartbeat service. A wildcard (*.example.com) matches subdomains only. Every name ends with a dot, as DNS Firewall stores it. Decided C: this named list, with AWS's managed malware and botnet lists blocked above it (step 1.3 spec, decision 5). | `list(string)` | <pre>[<br/>  "*.us-east-1.amazonaws.com.",<br/>  "iam.amazonaws.com.",<br/>  "sts.amazonaws.com.",<br/>  "s3.amazonaws.com.",<br/>  "*.s3.amazonaws.com.",<br/>  "*.ec2.internal.",<br/>  "github.com.",<br/>  "api.github.com.",<br/>  "ghcr.io.",<br/>  "pkg-containers.githubusercontent.com.",<br/>  "accounts.google.com.",<br/>  "oauth2.googleapis.com.",<br/>  "openidconnect.googleapis.com.",<br/>  "www.googleapis.com.",<br/>  "slack.com.",<br/>  "hooks.slack.com.",<br/>  "hc-ping.com."<br/>]</pre> | no |
| <a name="input_dns_firewall_block_managed_threat_lists"></a> [dns\_firewall\_block\_managed\_threat\_lists](#input\_dns\_firewall\_block\_managed\_threat\_lists) | Whether rules above the allow-list block AWS's managed lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl. On by default, as the operator decided (step 1.3 spec, decision 5, answered C). The rules take the catch-all rule's mode (dns\_firewall\_mode) while whether they block from the first demo is pending the operator (the same spec's pending decision 1 of 10 of 2026-12-29). | `bool` | `true` | no |
| <a name="input_dns_firewall_block_response"></a> [dns\_firewall\_block\_response](#input\_dns\_firewall\_block\_response) | The answer a blocked lookup gets in BLOCK mode: NODATA (the name exists, with no record of that type) or NXDOMAIN (no such name). Decided A, NODATA (step 1.3 spec, decision 3). | `string` | `"NODATA"` | no |
| <a name="input_dns_firewall_fail_open"></a> [dns\_firewall\_fail\_open](#input\_dns\_firewall\_fail\_open) | Whether Resolver lets lookups through unfiltered when DNS Firewall cannot evaluate them; false fails closed. Decided A, fail closed (step 1.3 spec, decision 2). | `bool` | `false` | no |
| <a name="input_dns_firewall_managed_threat_list_ids"></a> [dns\_firewall\_managed\_threat\_list\_ids](#input\_dns\_firewall\_managed\_threat\_list\_ids) | The IDs of AWS's managed domain lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl in the Region, keyed by those names (aws route53resolver list-firewall-domain-lists); the module checks each ID against its name. Needed while dns\_firewall\_block\_managed\_threat\_lists is on. | `map(string)` | `{}` | no |
| <a name="input_dns_firewall_mode"></a> [dns\_firewall\_mode](#input\_dns\_firewall\_mode) | What DNS Firewall does with a lookup outside the allow-list: ALERT logs it and lets it resolve (the first demo, to complete the list), BLOCK refuses it (plan step 1.3). | `string` | `"ALERT"` | no |
| <a name="input_dns_firewall_mutation_protection"></a> [dns\_firewall\_mutation\_protection](#input\_dns\_firewall\_mutation\_protection) | Whether the rule group's association with the VPC has mutation protection, which stops it being changed or removed until turned off; off lets the demo stack's destroy remove it. Off, as the operator decided (step 1.3 spec, decision 4, answered A). | `bool` | `false` | no |
| <a name="input_flow_log_aggregation_seconds"></a> [flow\_log\_aggregation\_seconds](#input\_flow\_log\_aggregation\_seconds) | The flow logs' maximum aggregation interval, 60 or 600 seconds; 60 matches the 1 minute AWS always uses on Nitro instances. Decided B, 60 seconds (step 1.3 spec, decision 6). | `number` | `60` | no |
| <a name="input_flow_log_prefix"></a> [flow\_log\_prefix](#input\_flow\_log\_prefix) | The key prefix under which the flow logs are written in the Log Archive bucket. | `string` | `"vpc-flow-logs"` | no |
| <a name="input_interface_endpoint_services"></a> [interface\_endpoint\_services](#input\_interface\_endpoint\_services) | AWS services reached through interface VPC endpoints with private DNS, by their short name (com.amazonaws.<region>.<name>): Secrets Manager, SQS and STS. EKS Auth (eks-auth), for EKS Pod Identity, is added only once the step 1.3 spec's pending decision on it is answered (a cost outside the spec; pending the operator). | `set(string)` | <pre>[<br/>  "secretsmanager",<br/>  "sqs",<br/>  "sts"<br/>]</pre> | no |
| <a name="input_log_archive_bucket_arn"></a> [log\_archive\_bucket\_arn](#input\_log\_archive\_bucket\_arn) | The ARN of the Log Archive account's bucket that receives the VPC flow logs and Resolver query logs; its bucket policy allows the log delivery service to write from this account. | `string` | n/a | yes |
| <a name="input_query_log_prefix"></a> [query\_log\_prefix](#input\_query\_log\_prefix) | The key prefix under which the Resolver query logs are written in the Log Archive bucket. | `string` | `"resolver-query-logs"` | no |
| <a name="input_site"></a> [site](#input\_site) | The site's code, the scope of the names that belong to the site rather than to its Region (the DNS Firewall and query-log names): rl-<site>-<purpose> (naming standard). | `string` | `"aws"` | no |
| <a name="input_site_code"></a> [site\_code](#input\_site\_code) | The Region's site code from the naming convention, the scope of the Region's resources (the VPC, subnets, endpoints): rl-<site\_code>-<purpose> (naming standard). | `string` | `"use1"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags added to every resource the module creates, on top of the provider's default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_dns_firewall_rule_group_id"></a> [dns\_firewall\_rule\_group\_id](#output\_dns\_firewall\_rule\_group\_id) | The DNS Firewall rule group associated with the VPC. |
| <a name="output_endpoint_security_group_id"></a> [endpoint\_security\_group\_id](#output\_endpoint\_security\_group\_id) | The security group of the interface VPC endpoints. |
| <a name="output_nat_gateway_ids"></a> [nat\_gateway\_ids](#output\_nat\_gateway\_ids) | The NAT Gateways' IDs. |
| <a name="output_private_route_table_ids"></a> [private\_route\_table\_ids](#output\_private\_route\_table\_ids) | The private route tables' IDs, in zone order a, b, c. |
| <a name="output_private_subnet_ids"></a> [private\_subnet\_ids](#output\_private\_subnet\_ids) | The private subnets' IDs, in zone order a, b, c. |
| <a name="output_public_subnet_ids"></a> [public\_subnet\_ids](#output\_public\_subnet\_ids) | The public subnets' IDs, in zone order a, b, c. |
| <a name="output_vpc_cidr_block"></a> [vpc\_cidr\_block](#output\_vpc\_cidr\_block) | The VPC's IPv4 range. |
| <a name="output_vpc_id"></a> [vpc\_id](#output\_vpc\_id) | The VPC's ID. |
<!-- END_TF_DOCS -->
<!-- vale on -->
