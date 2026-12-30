# The Log Archive destination of the aws.russetleaf.dev demo VPC's flow logs and
# Resolver query logs (Phase 3 step 1.3 spec, "Logs to Log Archive"): one bucket in
# Log Archive, rl-org-network-logs-<suffix>, with each kind of log under its own
# prefix, matching modules/vpc-network's single log_archive_bucket_arn. PENDING the
# operator: one bucket or one per kind of log is the step 1.3 spec's pending
# decision 7 of 10 (the network logs' bucket layout), built as its option A. The log
# configurations themselves are in envs/aws, created and destroyed with the demo
# stack; the bucket stays.
#
# The organization trail's data-event selectors name only the state and backup
# buckets (cloudtrail.tf), with no rule for Log Archive buckets, so the bucket is not
# added to them (step 1.3 spec). Whether the ProtectLogArchiveBuckets SCP (envs/org)
# covers rl-org-network-logs-* as it covers the other Log Archive buckets is PENDING
# the operator, since it changes a control: the step 1.3 spec's pending decision 3
# of 10.

module "network_logs" {
  source    = "./modules/network-logs"
  providers = { aws = aws.logs }

  bucket_name        = "rl-org-network-logs-${random_string.trail_suffix.result}"
  source_account_id  = var.account_ids["aws"]
  access_logs_bucket = aws_s3_bucket.access_logs.id
}
