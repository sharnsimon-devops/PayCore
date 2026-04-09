# =============================================================================
# PayCore — Prod Environment Variables
# =============================================================================

variable "project_name" {
  type    = string
  default = "paycore"
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "owner" {
  type    = string
  default = "devops-team"
}

variable "vpc_cidr" {
  type    = string
  default = "10.1.0.0/16"
}

variable "availability_zones" {
  type    = list(string)
  default = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.1.1.0/24", "10.1.2.0/24", "10.1.3.0/24"]
}

variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.1.10.0/24", "10.1.11.0/24", "10.1.12.0/24"]
}

variable "data_subnet_cidrs" {
  type    = list(string)
  default = ["10.1.20.0/24", "10.1.21.0/24", "10.1.22.0/24"]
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
  type      = string
  sensitive = true
}

variable "rotation_lambda_arn" {
  type        = string
  description = "ARN of the secret rotation Lambda"
  default     = ""
}

variable "alarm_sns_arns" {
  type        = list(string)
  description = "SNS topic ARNs for security alarms"
  default     = []
}
