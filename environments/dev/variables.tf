# =============================================================================
# PayCore — Dev Environment Variables
# =============================================================================

variable "project_name" {
  description = "Name prefix for all resources"
  type        = string
  default     = "paycore"
}

variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "owner" {
  description = "Owner tag value (your name or team)"
  type        = string
  default     = "devops-team"
}

variable "vpc_cidr" {
  description = "CIDR block for the dev VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "AZs to deploy into"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "public_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "data_subnet_cidrs" {
  type    = list(string)
  default = ["10.0.20.0/24", "10.0.21.0/24"]
}

variable "db_master_username" {
  description = "Aurora master username — set via TF_VAR_db_master_username"
  type        = string
  sensitive   = true
}

variable "db_master_password" {
  description = "Aurora master password — set via TF_VAR_db_master_password"
  type        = string
  sensitive   = true
}

variable "payment_api_key_value" {
  description = "External payment processor API key — set via TF_VAR_payment_api_key_value"
  type        = string
  sensitive   = true
  default     = "REPLACE_ME_DO_NOT_COMMIT"
}
