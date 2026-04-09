# =============================================================================
# PayCore — Database Module
# Creates: KMS CMK, Aurora MySQL cluster (encrypted, Multi-AZ),
#          DB subnet group, security group, parameter group
# PCI-DSS: Requirement 3 — Protect stored cardholder data
# =============================================================================

# -----------------------------------------------------------------------------
# KMS Customer Managed Key — Payment Data Encryption
# -----------------------------------------------------------------------------
resource "aws_kms_key" "payment_data" {
  description             = "CMK for payment data encryption (RDS, S3, Secrets)"
  deletion_window_in_days = 30
  enable_key_rotation     = true # Auto-rotates annually — PCI-DSS Req 3.6

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM root access"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow RDS to use the key"
        Effect = "Allow"
        Principal = {
          Service = "rds.amazonaws.com"
        }
        Action   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:CreateGrant", "kms:DescribeKey"]
        Resource = "*"
      }
    ]
  })

  tags = merge(var.tags, {
    Name        = "${var.project_name}-payment-data-cmk"
    PCIRequirement = "3"
  })
}

resource "aws_kms_alias" "payment_data" {
  name          = "alias/${var.project_name}-payment-data"
  target_key_id = aws_kms_key.payment_data.key_id
}

data "aws_caller_identity" "current" {}

# -----------------------------------------------------------------------------
# DB Subnet Group — data tier subnets only
# -----------------------------------------------------------------------------
resource "aws_db_subnet_group" "aurora" {
  name        = "${var.project_name}-aurora-subnet-group"
  description = "Subnet group for PayCore Aurora cluster — isolated data tier"
  subnet_ids  = var.data_subnet_ids

  tags = merge(var.tags, {
    Name = "${var.project_name}-aurora-subnet-group"
  })
}

# -----------------------------------------------------------------------------
# Security Group — Aurora cluster
# Only accept connections from EKS nodes
# -----------------------------------------------------------------------------
resource "aws_security_group" "aurora" {
  name        = "${var.project_name}-aurora-sg"
  description = "Allow MySQL traffic only from EKS nodes"
  vpc_id      = var.vpc_id

  ingress {
    description     = "MySQL from EKS nodes only"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [var.eks_node_security_group_id]
  }

  egress {
    description = "No outbound internet — isolated data subnet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-aurora-sg"
  })
}

# -----------------------------------------------------------------------------
# Aurora Parameter Group — security hardening
# -----------------------------------------------------------------------------
resource "aws_rds_cluster_parameter_group" "aurora" {
  name        = "${var.project_name}-aurora-params"
  family      = "aurora-mysql8.0"
  description = "PayCore Aurora parameter group — security hardened"

  # Require TLS for all connections — PCI-DSS Requirement 4
  parameter {
    name  = "require_secure_transport"
    value = "ON"
  }

  # Enable audit logging — PCI-DSS Requirement 10
  parameter {
    name  = "server_audit_logging"
    value = "1"
  }

  parameter {
    name  = "server_audit_events"
    value = "CONNECT,QUERY,QUERY_DCL,QUERY_DDL,QUERY_DML"
  }

  tags = var.tags
}

# -----------------------------------------------------------------------------
# Aurora MySQL Cluster
# -----------------------------------------------------------------------------
resource "aws_rds_cluster" "aurora" {
  cluster_identifier = "${var.project_name}-aurora"
  engine             = "aurora-mysql"
  engine_version     = "8.0.mysql_aurora.3.04.0"
  database_name      = "paycore"
  master_username    = var.db_master_username
  master_password    = var.db_master_password

  db_subnet_group_name            = aws_db_subnet_group.aurora.name
  vpc_security_group_ids          = [aws_security_group.aurora.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.aurora.name

  # Encryption at rest — PCI-DSS Requirement 3.4
  storage_encrypted = true
  kms_key_id        = aws_kms_key.payment_data.arn

  # Backups — PCI-DSS Requirement 9
  backup_retention_period = var.backup_retention_days
  preferred_backup_window = "02:00-03:00"

  # Deletion protection — prevent accidental removal in prod
  deletion_protection = var.deletion_protection

  # Disable public access — data stays in isolated subnet
  publicly_accessible = false

  # Enable CloudWatch logs for audit trail
  enabled_cloudwatch_logs_exports = ["audit", "error", "general", "slowquery"]

  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = "${var.project_name}-aurora-final-snapshot"

  tags = merge(var.tags, {
    Name           = "${var.project_name}-aurora"
    PCIRequirement = "3"
  })
}

# -----------------------------------------------------------------------------
# Aurora Cluster Instances
# -----------------------------------------------------------------------------
resource "aws_rds_cluster_instance" "aurora" {
  count = var.aurora_instance_count

  identifier         = "${var.project_name}-aurora-${count.index + 1}"
  cluster_identifier = aws_rds_cluster.aurora.id
  instance_class     = var.aurora_instance_class
  engine             = aws_rds_cluster.aurora.engine
  engine_version     = aws_rds_cluster.aurora.engine_version

  db_subnet_group_name    = aws_db_subnet_group.aurora.name
  publicly_accessible     = false
  auto_minor_version_upgrade = true

  # Performance Insights for monitoring (free tier)
  performance_insights_enabled = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-aurora-instance-${count.index + 1}"
  })
}

# -----------------------------------------------------------------------------
# ElastiCache Redis — session caching
# -----------------------------------------------------------------------------
resource "aws_elasticache_subnet_group" "redis" {
  name        = "${var.project_name}-redis-subnet-group"
  description = "Subnet group for PayCore Redis — isolated data tier"
  subnet_ids  = var.data_subnet_ids

  tags = var.tags
}

resource "aws_security_group" "redis" {
  name        = "${var.project_name}-redis-sg"
  description = "Allow Redis traffic only from EKS nodes"
  vpc_id      = var.vpc_id

  ingress {
    description     = "Redis from EKS nodes only"
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [var.eks_node_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-redis-sg"
  })
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = "${var.project_name}-redis"
  description          = "PayCore Redis cluster — encrypted in transit and at rest"

  node_type            = var.redis_node_type
  num_cache_clusters   = var.redis_num_replicas
  port                 = 6379

  subnet_group_name  = aws_elasticache_subnet_group.redis.name
  security_group_ids = [aws_security_group.redis.id]

  # Encryption — PCI-DSS Requirements 3 and 4
  at_rest_encryption_enabled  = true
  transit_encryption_enabled  = true
  kms_key_id                  = aws_kms_key.payment_data.arn

  automatic_failover_enabled = var.redis_num_replicas > 1

  tags = merge(var.tags, {
    Name           = "${var.project_name}-redis"
    PCIRequirement = "3,4"
  })
}
