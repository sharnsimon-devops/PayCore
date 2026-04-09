# =============================================================================
# PayCore — Secrets Module
# Creates: Secrets Manager secrets with KMS CMK, auto-rotation,
#          resource policies (least privilege access)
# PCI-DSS: Requirement 3.5 — Cryptographic key management
# =============================================================================

# -----------------------------------------------------------------------------
# Database Credentials Secret
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "db_credentials" {
  name                    = "${var.project_name}/database/credentials"
  description             = "PayCore Aurora database master credentials"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = 30

  tags = merge(var.tags, {
    Name           = "${var.project_name}-db-credentials"
    PCIRequirement = "3.5"
  })
}

resource "aws_secretsmanager_secret_version" "db_credentials" {
  secret_id = aws_secretsmanager_secret.db_credentials.id

  secret_string = jsonencode({
    username = var.db_master_username
    password = var.db_master_password
    host     = var.aurora_endpoint
    port     = 3306
    dbname   = "paycore"
  })
}

# Enable automatic rotation — PCI-DSS Requirement 3.6
resource "aws_secretsmanager_secret_rotation" "db_credentials" {
  count               = var.enable_rotation ? 1 : 0
  secret_id           = aws_secretsmanager_secret.db_credentials.id
  rotation_lambda_arn = var.rotation_lambda_arn

  rotation_rules {
    automatically_after_days = 30 # Rotate every 30 days
  }
}

# -----------------------------------------------------------------------------
# Payment API Key Secret
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "payment_api_key" {
  name                    = "${var.project_name}/payment/api-key"
  description             = "PayCore external payment processor API key"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = 30

  tags = merge(var.tags, {
    Name           = "${var.project_name}-payment-api-key"
    PCIRequirement = "3.5"
  })
}

resource "aws_secretsmanager_secret_version" "payment_api_key" {
  secret_id     = aws_secretsmanager_secret.payment_api_key.id
  secret_string = var.payment_api_key_value
}

# -----------------------------------------------------------------------------
# JWT Secret
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "jwt_secret" {
  name                    = "${var.project_name}/auth/jwt-secret"
  description             = "PayCore JWT signing secret"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = 30

  tags = merge(var.tags, {
    Name           = "${var.project_name}-jwt-secret"
    PCIRequirement = "3.5"
  })
}

resource "random_password" "jwt_secret" {
  length           = 64
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret_version" "jwt_secret" {
  secret_id     = aws_secretsmanager_secret.jwt_secret.id
  secret_string = random_password.jwt_secret.result
}

# -----------------------------------------------------------------------------
# Resource Policy — restrict access to IRSA roles only
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret_policy" "db_credentials" {
  secret_arn = aws_secretsmanager_secret.db_credentials.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowIRSARolesOnly"
        Effect = "Allow"
        Principal = {
          AWS = var.allowed_role_arns
        }
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = "*"
      },
      {
        Sid    = "DenyAllOthers"
        Effect = "Deny"
        Principal = {
          AWS = "*"
        }
        Action    = ["secretsmanager:GetSecretValue"]
        Resource  = "*"
        Condition = {
          ArnNotLike = {
            "aws:PrincipalArn" = var.allowed_role_arns
          }
        }
      }
    ]
  })
}
