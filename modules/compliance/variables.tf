# =============================================================================
# PayCore — Compliance Module Variables
# =============================================================================

variable "project_name" {
  type = string
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for encrypting audit logs"
}

variable "audit_log_retention_years" {
  type        = number
  description = "Years to retain audit logs in S3 (PCI-DSS Req 10 = 1yr minimum, 7yr recommended)"
  default     = 1
}

variable "force_destroy_audit_logs" {
  type        = bool
  description = "Allow terraform destroy to delete audit logs (false in prod)"
  default     = true
}

variable "alarm_sns_arns" {
  type        = list(string)
  description = "SNS topic ARNs for CloudWatch alarm notifications"
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
