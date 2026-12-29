# The summary queues in russetleaf-onprem (Phase 2 step 1.2 spec, "Approach";
# ADR 2002): WordPress sends a post's ID to the queue when the post is published, and
# the summarizer receives it; a message that fails 5 times moves to the dead-letter
# queue. Each is built by modules/sqs-queue. The production queue's name is the
# naming standard's own example; the names of the dead-letter queues and of the
# staging copies (decision 6) and the encryption (decision 4) are pending the operator,
# so they are variables with no default (variables.tf) and nothing here is applied
# until those answers are in onprem.auto.tfvars. The scoped users' rights on the queues
# (decision 7) are not built here yet.

module "post_summaries" {
  source = "../../modules/sqs-queue"

  name       = "rl-onprem-post-summaries"
  dlq_name   = var.summary_queue_names.prod_dlq
  sse        = var.summary_queue_sse
  kms_key_id = var.summary_queue_kms_key_id
}

# Staging's copy (step 5.6's on-demand staging), tagged Env=staging
module "post_summaries_staging" {
  source = "../../modules/sqs-queue"
  providers = {
    aws = aws.staging
  }

  name       = var.summary_queue_names.staging
  dlq_name   = var.summary_queue_names.staging_dlq
  sse        = var.summary_queue_sse
  kms_key_id = var.summary_queue_kms_key_id
}
