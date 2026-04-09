# =============================================================================
# PayCore — Secrets Module Variables
# =============================================================================

variable "project_name" {
  type = string
}

variable "kms_key_arn" {
  type        = string
  description = "ARN of the KMS CMK used to encrypt secrets"
}

variable "aurora_endpoint" {
  type        = string
  description = "Aurora cluster writer endpoint"
}

variable "db_master_username" {
  type      = string
  sensitive = true
}

variable "db_master_password" {
  type      = string
  sensitive = true
}

variable "payment_api_key_value" {
  type        = string
  sensitive   = true
  description = "External payment processor API key (set via TF_VAR or tfvars)"
}

variable "allowed_role_arns" {
  type        = list(string)
  description = "IAM role ARNs permitted to read secrets (IRSA roles)"
  default     = []
}

variable "enable_rotation" {
  type        = bool
  description = "Enable automatic secret rotation via Lambda"
  default     = false
}

variable "rotation_lambda_arn" {
  type        = string
  description = "ARN of the Lambda function used for secret rotation"
  default     = ""
}

variable "tags" {
  type    = map(string)
  default = {}
}
