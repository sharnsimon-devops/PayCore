# =============================================================================
# PayCore — Zero-Trust Module Variables
# =============================================================================

variable "project_name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "private_route_table_ids" {
  type        = list(string)
  description = "Route table IDs for S3 Gateway endpoint association"
}

variable "tags" {
  type    = map(string)
  default = {}
}
