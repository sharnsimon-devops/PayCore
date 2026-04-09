# =============================================================================
# PayCore — Prod Environment
# Full HA: NAT per AZ, Multi-AZ Aurora, larger instances,
# 7-year audit retention, deletion protection on
# =============================================================================

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.common_tags
  }
}

locals {
  common_tags = {
    Project     = "PayCore"
    Environment = "prod"
    ManagedBy   = "Terraform"
    Owner       = var.owner
    CostCenter  = "engineering"
    Compliance  = "PCI-DSS"
  }
}

module "networking" {
  source = "../../modules/networking"

  project_name         = var.project_name
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  data_subnet_cidrs    = var.data_subnet_cidrs
  single_nat_gateway   = false # Prod: NAT per AZ for HA
  flow_log_retention_days = 365

  tags = local.common_tags
}

module "zero_trust" {
  source = "../../modules/zero-trust"

  project_name            = var.project_name
  vpc_id                  = module.networking.vpc_id
  vpc_cidr                = module.networking.vpc_cidr
  region                  = var.region
  private_subnet_ids      = module.networking.private_subnet_ids
  private_route_table_ids = []

  tags = local.common_tags
}

module "database" {
  source = "../../modules/database"

  project_name               = var.project_name
  vpc_id                     = module.networking.vpc_id
  vpc_cidr                   = module.networking.vpc_cidr
  data_subnet_ids            = module.networking.data_subnet_ids
  eks_node_security_group_id = module.eks.node_security_group_id

  db_master_username    = var.db_master_username
  db_master_password    = var.db_master_password
  aurora_instance_class = "db.r6g.large"  # Prod: memory-optimised
  aurora_instance_count = 2               # Prod: writer + reader
  backup_retention_days = 35              # Maximum Aurora retention
  deletion_protection   = true            # Prevent accidental deletion
  skip_final_snapshot   = false           # Always snapshot on destroy

  redis_node_type    = "cache.r6g.large"
  redis_num_replicas = 2 # Primary + replica for HA

  tags = local.common_tags
}

module "secrets" {
  source = "../../modules/secrets"

  project_name          = var.project_name
  kms_key_arn           = module.database.kms_key_arn
  aurora_endpoint       = module.database.aurora_cluster_endpoint
  db_master_username    = var.db_master_username
  db_master_password    = var.db_master_password
  payment_api_key_value = var.payment_api_key_value
  enable_rotation       = true
  rotation_lambda_arn   = var.rotation_lambda_arn

  allowed_role_arns = [
    module.eks.payment_service_role_arn,
    module.eks.transaction_service_role_arn,
  ]

  tags = local.common_tags
}

module "eks" {
  source = "../../modules/eks"

  project_name       = var.project_name
  vpc_id             = module.networking.vpc_id
  private_subnet_ids = module.networking.private_subnet_ids
  public_subnet_ids  = module.networking.public_subnet_ids

  kubernetes_version = "1.29"
  node_instance_type = "t3.large"  # Prod: larger nodes
  node_desired_count = 3
  node_min_count     = 3
  node_max_count     = 8

  payment_secret_arns = module.secrets.all_secret_arns
  kms_key_arns        = [module.database.kms_key_arn]

  tags = local.common_tags
}

module "api_gateway" {
  source = "../../modules/api-gateway"

  project_name           = var.project_name
  environment            = "prod"
  waf_rate_limit         = 500   # Prod: higher limits
  waf_log_retention_days = 365
  api_burst_limit        = 200
  api_rate_limit         = 100
  api_quota_limit        = 100000

  tags = local.common_tags
}

module "compliance" {
  source = "../../modules/compliance"

  project_name              = var.project_name
  kms_key_arn               = module.database.kms_key_arn
  audit_log_retention_years = 7    # PCI-DSS recommended 7 years
  force_destroy_audit_logs  = false # Immutable in prod
  alarm_sns_arns            = var.alarm_sns_arns

  tags = local.common_tags
}
