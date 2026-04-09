# =============================================================================
# PayCore — Database Module Outputs
# =============================================================================

output "aurora_cluster_endpoint" {
  description = "Writer endpoint for the Aurora cluster"
  value       = aws_rds_cluster.aurora.endpoint
}

output "aurora_reader_endpoint" {
  description = "Reader endpoint for Aurora read replicas"
  value       = aws_rds_cluster.aurora.reader_endpoint
}

output "aurora_cluster_id" {
  description = "Cluster identifier"
  value       = aws_rds_cluster.aurora.cluster_identifier
}

output "aurora_security_group_id" {
  description = "Security group ID for the Aurora cluster"
  value       = aws_security_group.aurora.id
}

output "kms_key_arn" {
  description = "ARN of the KMS key used for payment data encryption"
  value       = aws_kms_key.payment_data.arn
}

output "kms_key_id" {
  description = "ID of the KMS CMK"
  value       = aws_kms_key.payment_data.key_id
}

output "redis_endpoint" {
  description = "Primary endpoint for the Redis cluster"
  value       = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "redis_security_group_id" {
  description = "Security group ID for the Redis cluster"
  value       = aws_security_group.redis.id
}
