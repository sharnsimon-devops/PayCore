# =============================================================================
# PayCore — Secrets Module Outputs
# =============================================================================

output "db_credentials_secret_arn" {
  description = "ARN of the database credentials secret"
  value       = aws_secretsmanager_secret.db_credentials.arn
}

output "payment_api_key_secret_arn" {
  description = "ARN of the payment API key secret"
  value       = aws_secretsmanager_secret.payment_api_key.arn
}

output "jwt_secret_arn" {
  description = "ARN of the JWT signing secret"
  value       = aws_secretsmanager_secret.jwt_secret.arn
}

output "all_secret_arns" {
  description = "List of all secret ARNs (for IRSA policy attachment)"
  value = [
    aws_secretsmanager_secret.db_credentials.arn,
    aws_secretsmanager_secret.payment_api_key.arn,
    aws_secretsmanager_secret.jwt_secret.arn,
  ]
}
