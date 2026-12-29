# The network's logs, delivered to the Log Archive account's bucket (Phase 3 plan step
# 1.3): VPC flow logs of all traffic, and Route 53 Resolver query logs of every lookup
# from the VPC, with DNS Firewall's action on it, for forensics and for reviewing the
# firewall's blocked lookups. Both go straight to S3, so no IAM role is needed here;
# the bucket's policy, in the Log Archive account, allows the log delivery service to
# write from this account, and the bucket's retention and Object Lock apply.

resource "aws_flow_log" "this" {
  vpc_id                   = aws_vpc.this.id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = "${var.log_archive_bucket_arn}/${var.flow_log_prefix}/"
  max_aggregation_interval = var.flow_log_aggregation_seconds

  destination_options {
    file_format                = "parquet"
    hive_compatible_partitions = true
    per_hour_partition         = true
  }

  tags = merge(var.tags, { Name = "${local.prefix}-flow-logs" })
}

resource "aws_route53_resolver_query_log_config" "this" {
  name            = "${local.site_prefix}-resolver-queries"
  destination_arn = "${var.log_archive_bucket_arn}/${var.query_log_prefix}"

  tags = var.tags
}

resource "aws_route53_resolver_query_log_config_association" "this" {
  resolver_query_log_config_id = aws_route53_resolver_query_log_config.this.id
  resource_id                  = aws_vpc.this.id
}
