output "name" {
  description = "The queue's name."
  value       = aws_sqs_queue.this.name
}

output "arn" {
  description = "The queue's ARN, for the scoped users' policies and KEDA's scaler."
  value       = aws_sqs_queue.this.arn
}

output "url" {
  description = "The queue's URL, which the producers and consumers use."
  value       = aws_sqs_queue.this.id
}

output "dlq_name" {
  description = "The dead-letter queue's name."
  value       = aws_sqs_queue.dlq.name
}

output "dlq_arn" {
  description = "The dead-letter queue's ARN."
  value       = aws_sqs_queue.dlq.arn
}

output "dlq_url" {
  description = "The dead-letter queue's URL."
  value       = aws_sqs_queue.dlq.id
}
