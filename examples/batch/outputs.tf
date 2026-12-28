output "schedule_arn" {
  description = "ARN của EventBridge Scheduler schedule"
  value       = aws_scheduler_schedule.job.arn
}

output "task_definition_family" {
  description = "Task family của job (dùng cho run-task thủ công)"
  value       = aws_ecs_task_definition.job.family
}

output "log_group_name" {
  description = "Log group của job"
  value       = aws_cloudwatch_log_group.job.name
}

output "alerts_topic_arn" {
  description = "SNS topic nhận cảnh báo job lỗi"
  value       = aws_sns_topic.alerts.arn
}

output "dlq_url" {
  description = "DLQ của scheduler"
  value       = aws_sqs_queue.dlq.url
}
