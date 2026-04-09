# =============================================================================
# PayCore — Compliance Module Outputs
# =============================================================================

output "audit_log_bucket_name" {
  description = "Name of the S3 bucket storing audit logs"
  value       = aws_s3_bucket.audit_logs.id
}

output "audit_log_bucket_arn" {
  description = "ARN of the audit log S3 bucket"
  value       = aws_s3_bucket.audit_logs.arn
}

output "cloudtrail_arn" {
  description = "ARN of the CloudTrail trail"
  value       = aws_cloudtrail.paycore.arn
}

output "cloudtrail_log_group_name" {
  description = "CloudWatch log group name for CloudTrail logs"
  value       = aws_cloudwatch_log_group.cloudtrail.name
}

output "config_recorder_name" {
  description = "Name of the AWS Config recorder"
  value       = aws_config_configuration_recorder.paycore.name
}
