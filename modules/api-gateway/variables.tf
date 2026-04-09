# =============================================================================
# PayCore — API Gateway Module Variables
# =============================================================================

variable "project_name" {
  description = "Name prefix used on all resources"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev or prod)"
  type        = string
}

variable "waf_rate_limit" {
  description = "Max requests per IP per 5 minutes before WAF blocks"
  type        = number
  default     = 100
}

variable "waf_log_retention_days" {
  description = "Days to retain WAF and API Gateway logs"
  type        = number
  default     = 90
}

variable "api_burst_limit" {
  description = "API Gateway burst limit (requests per second spike)"
  type        = number
  default     = 50
}

variable "api_rate_limit" {
  description = "API Gateway steady-state rate limit (requests per second)"
  type        = number
  default     = 25
}

variable "api_quota_limit" {
  description = "Maximum API requests per day per consumer"
  type        = number
  default     = 10000
}

variable "tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default     = {}
}
