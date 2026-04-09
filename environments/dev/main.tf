# =============================================================================
# PayCore — Dev Environment
# Wires all modules together for the development environment
# Smaller instance sizes, single NAT, shorter retention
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

# -----------------------------------------------------------------------------
# Locals
# -----------------------------------------------------------------------------
locals {
  common_tags = {
    Project     = "PayCore"
    Environment = "dev"
    ManagedBy   = "Terraform"
    Owner       = var.owner
    CostCenter  = "engineering"
  }
}

# -----------------------------------------------------------------------------
# Module: Networking
# -----------------------------------------------------------------------------
module "networking" {
  source = "../../modules/networking"

  project_name         = var.project_name
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
  data_subnet_cidrs    = var.data_subnet_cidrs
  single_nat_gateway   = true # Dev: save cost with single NAT
  flow_log_retention_days = 90

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: Zero-Trust (VPC Endpoints + Security Groups)
# -----------------------------------------------------------------------------
module "zero_trust" {
  source = "../../modules/zero-trust"

  project_name            = var.project_name
  vpc_id                  = module.networking.vpc_id
  vpc_cidr                = module.networking.vpc_cidr
  region                  = var.region
  private_subnet_ids      = module.networking.private_subnet_ids
  private_route_table_ids = [] # Set after networking outputs available

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: Database
# -----------------------------------------------------------------------------
module "database" {
  source = "../../modules/database"

  project_name               = var.project_name
  vpc_id                     = module.networking.vpc_id
  vpc_cidr                   = module.networking.vpc_cidr
  data_subnet_ids            = module.networking.data_subnet_ids
  eks_node_security_group_id = module.eks.node_security_group_id

  db_master_username    = var.db_master_username
  db_master_password    = var.db_master_password
  aurora_instance_class = "db.t3.medium"
  aurora_instance_count = 1
  backup_retention_days = 3
  deletion_protection   = false
  skip_final_snapshot   = true

  redis_node_type    = "cache.t3.micro"
  redis_num_replicas = 1

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: Secrets
# -----------------------------------------------------------------------------
module "secrets" {
  source = "../../modules/secrets"

  project_name          = var.project_name
  kms_key_arn           = module.database.kms_key_arn
  aurora_endpoint       = module.database.aurora_cluster_endpoint
  db_master_username    = var.db_master_username
  db_master_password    = var.db_master_password
  payment_api_key_value = var.payment_api_key_value
  enable_rotation       = false # Rotation Lambda not set up in dev

  allowed_role_arns = [
    module.eks.payment_service_role_arn,
    module.eks.transaction_service_role_arn,
  ]

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: EKS
# -----------------------------------------------------------------------------
module "eks" {
  source = "../../modules/eks"

  project_name       = var.project_name
  vpc_id             = module.networking.vpc_id
  private_subnet_ids = module.networking.private_subnet_ids
  public_subnet_ids  = module.networking.public_subnet_ids

  kubernetes_version = "1.29"
  node_instance_type = "t3.medium"
  node_desired_count = 2
  node_min_count     = 2
  node_max_count     = 4

  payment_secret_arns = module.secrets.all_secret_arns
  kms_key_arns        = [module.database.kms_key_arn]

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: API Gateway + WAF
# -----------------------------------------------------------------------------
module "api_gateway" {
  source = "../../modules/api-gateway"

  project_name           = var.project_name
  environment            = "dev"
  waf_rate_limit         = 100
  waf_log_retention_days = 90
  api_burst_limit        = 50
  api_rate_limit         = 25
  api_quota_limit        = 10000

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Module: Compliance
# -----------------------------------------------------------------------------
module "compliance" {
  source = "../../modules/compliance"

  project_name              = var.project_name
  kms_key_arn               = module.database.kms_key_arn
  audit_log_retention_years = 1
  force_destroy_audit_logs  = true # Allow cleanup in dev
  alarm_sns_arns            = []

  tags = local.common_tags
}
