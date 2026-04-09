# =============================================================================
# PayCore — API Gateway Module Outputs
# =============================================================================

output "api_gateway_id" {
  description = "ID of the API Gateway REST API"
  value       = aws_api_gateway_rest_api.paycore.id
}

output "api_gateway_invoke_url" {
  description = "URL to invoke the API Gateway stage"
  value       = aws_api_gateway_stage.paycore.invoke_url
}

output "waf_web_acl_arn" {
  description = "ARN of the WAF Web ACL"
  value       = aws_wafv2_web_acl.paycore.arn
}

output "api_key_value" {
  description = "API key value (sensitive)"
  value       = aws_api_gateway_api_key.paycore.value
  sensitive   = true
}

output "api_gateway_stage_arn" {
  description = "ARN of the API Gateway stage (used for WAF association)"
  value       = aws_api_gateway_stage.paycore.arn
}
