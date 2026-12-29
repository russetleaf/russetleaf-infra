output "topic_arns" {
  description = "The SNS topics' ARNs, by key: alerts and critical, and costs only when costs_alerts is true (step 1.7 decision 2, pending)."
  value       = { for key, topic in aws_sns_topic.this : key => topic.arn }
}

output "alarm_names" {
  description = "The CloudWatch alarms' names, for aws cloudwatch set-alarm-state in the step's test."
  value       = concat([for alarm in aws_cloudwatch_metric_alarm.this : alarm.alarm_name], aws_cloudwatch_metric_alarm.alb_5xx_rate[*].alarm_name)
}

output "kms_key_policy_json" {
  description = "The statements the topics' KMS key policy needs, as a JSON policy document to merge into it (source_policy_documents)."
  value       = data.aws_iam_policy_document.kms.json
}

output "chat_role_arn" {
  description = "The Amazon Q Developer channels' IAM role."
  value       = aws_iam_role.chat.arn
}
