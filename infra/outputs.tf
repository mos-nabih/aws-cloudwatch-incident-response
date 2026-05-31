output "service_url" {
  description = "Public URL for the FastAPI checkout service through the Application Load Balancer."
  value       = "http://${aws_lb.app.dns_name}"
}

output "alb_dns_name" {
  description = "Application Load Balancer DNS name."
  value       = aws_lb.app.dns_name
}

output "instance_direct_url" {
  description = "Direct EC2 URL for SSH/debugging only. App traffic should use service_url."
  value       = "http://${aws_instance.app.public_dns}:8080"
}

output "instance_id" {
  description = "EC2 instance ID."
  value       = aws_instance.app.id
}

output "dashboard_name" {
  description = "CloudWatch dashboard name."
  value       = aws_cloudwatch_dashboard.service.dashboard_name
}

output "sns_topic_arn" {
  description = "SNS topic ARN for alarms."
  value       = aws_sns_topic.alerts.arn
}

output "log_group_name" {
  description = "CloudWatch application log group."
  value       = aws_cloudwatch_log_group.app.name
}
