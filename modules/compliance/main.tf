# =============================================================================
# PayCore — Compliance Module
# Creates: CloudTrail (tamper-proof), S3 audit log bucket (object lock),
#          AWS Config rules, Security Hub, CloudWatch alarms
# PCI-DSS: Requirement 10 — Track and monitor all access
#          Requirement 11 — Test security systems regularly
# =============================================================================

# -----------------------------------------------------------------------------
# S3 Bucket for CloudTrail Audit Logs — tamper-proof with Object Lock
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "audit_logs" {
  bucket        = "${var.project_name}-audit-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.force_destroy_audit_logs # false in prod

  tags = merge(var.tags, {
    Name           = "${var.project_name}-audit-logs"
    PCIRequirement = "10"
  })
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# Enable Object Lock — prevents deletion or modification of log files
resource "aws_s3_bucket_object_lock_configuration" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  rule {
    default_retention {
      mode  = "COMPLIANCE"          # COMPLIANCE = immutable, even root can't delete
      years = var.audit_log_retention_years
    }
  }
}

# Enable versioning (required for Object Lock)
resource "aws_s3_bucket_versioning" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt audit logs with KMS
resource "aws_s3_bucket_server_side_encryption_configuration" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

# Block all public access — non-negotiable for audit logs
resource "aws_s3_bucket_public_access_block" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Bucket policy — allow CloudTrail to write, deny everyone else
resource "aws_s3_bucket_policy" "audit_logs" {
  bucket = aws_s3_bucket.audit_logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AWSCloudTrailAclCheck"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.audit_logs.arn
      },
      {
        Sid    = "AWSCloudTrailWrite"
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.audit_logs.arn}/cloudtrail/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl" = "bucket-owner-full-control"
          }
        }
      },
      {
        Sid    = "DenyUnencryptedObjectUploads"
        Effect = "Deny"
        Principal = "*"
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.audit_logs.arn}/*"
        Condition = {
          StringNotEquals = {
            "s3:x-amz-server-side-encryption" = "aws:kms"
          }
        }
      },
      {
        Sid       = "DenyHTTP"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.audit_logs.arn,
          "${aws_s3_bucket.audit_logs.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# CloudTrail — Log all API calls
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "cloudtrail" {
  name              = "/aws/cloudtrail/${var.project_name}"
  retention_in_days = 365 # CloudWatch retention (S3 is long-term)
  kms_key_id        = var.kms_key_arn

  tags = var.tags
}

resource "aws_iam_role" "cloudtrail" {
  name = "${var.project_name}-cloudtrail-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudtrail.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy" "cloudtrail" {
  name = "${var.project_name}-cloudtrail-policy"
  role = aws_iam_role.cloudtrail.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.cloudtrail.arn}:*"
    }]
  })
}

resource "aws_cloudtrail" "paycore" {
  name                          = "${var.project_name}-trail"
  s3_bucket_name                = aws_s3_bucket.audit_logs.id
  s3_key_prefix                 = "cloudtrail"
  include_global_service_events = true
  is_multi_region_trail         = true   # Catch all regions
  enable_log_file_validation    = true   # Detect log tampering
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.cloudtrail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.cloudtrail.arn
  kms_key_id                    = var.kms_key_arn

  event_selector {
    read_write_type           = "All"
    include_management_events = true

    data_resource {
      type   = "AWS::S3::Object"
      values = ["${aws_s3_bucket.audit_logs.arn}/"]
    }
  }

  depends_on = [aws_s3_bucket_policy.audit_logs]

  tags = merge(var.tags, {
    Name           = "${var.project_name}-trail"
    PCIRequirement = "10"
  })
}

# -----------------------------------------------------------------------------
# AWS Config — Continuous compliance monitoring
# -----------------------------------------------------------------------------
resource "aws_config_configuration_recorder" "paycore" {
  name     = "${var.project_name}-config-recorder"
  role_arn = aws_iam_role.config.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_iam_role" "config" {
  name = "${var.project_name}-config-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "config.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "config" {
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWS_ConfigRole"
  role       = aws_iam_role.config.name
}

resource "aws_config_delivery_channel" "paycore" {
  name           = "${var.project_name}-config-delivery"
  s3_bucket_name = aws_s3_bucket.audit_logs.id
  s3_key_prefix  = "config"

  depends_on = [aws_config_configuration_recorder.paycore]
}

resource "aws_config_configuration_recorder_status" "paycore" {
  name       = aws_config_configuration_recorder.paycore.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.paycore]
}

# Config Rules — PCI-DSS compliance checks
resource "aws_config_config_rule" "rds_encryption" {
  name        = "${var.project_name}-rds-encryption-check"
  description = "PCI-DSS Req 3 — Check RDS storage is encrypted"

  source {
    owner             = "AWS"
    source_identifier = "RDS_STORAGE_ENCRYPTED"
  }

  depends_on = [aws_config_configuration_recorder_status.paycore]
}

resource "aws_config_config_rule" "s3_encryption" {
  name        = "${var.project_name}-s3-encryption-check"
  description = "PCI-DSS Req 3 — Check S3 server-side encryption enabled"

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_SERVER_SIDE_ENCRYPTION_ENABLED"
  }

  depends_on = [aws_config_configuration_recorder_status.paycore]
}

resource "aws_config_config_rule" "cloudtrail_enabled" {
  name        = "${var.project_name}-cloudtrail-check"
  description = "PCI-DSS Req 10 — Check CloudTrail is enabled"

  source {
    owner             = "AWS"
    source_identifier = "CLOUD_TRAIL_ENABLED"
  }

  depends_on = [aws_config_configuration_recorder_status.paycore]
}

resource "aws_config_config_rule" "root_mfa" {
  name        = "${var.project_name}-root-mfa-check"
  description = "PCI-DSS Req 8 — Check root account has MFA"

  source {
    owner             = "AWS"
    source_identifier = "ROOT_ACCOUNT_MFA_ENABLED"
  }

  depends_on = [aws_config_configuration_recorder_status.paycore]
}

resource "aws_config_config_rule" "iam_no_inline" {
  name        = "${var.project_name}-iam-no-inline-policy"
  description = "PCI-DSS Req 7 — No inline IAM policies"

  source {
    owner             = "AWS"
    source_identifier = "IAM_NO_INLINE_POLICY_CHECK"
  }

  depends_on = [aws_config_configuration_recorder_status.paycore]
}

# -----------------------------------------------------------------------------
# Security Hub — Centralised security findings
# -----------------------------------------------------------------------------
resource "aws_securityhub_account" "paycore" {}

resource "aws_securityhub_standards_subscription" "pci_dss" {
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.name}::standards/pci-dss/v/3.2.1"
  depends_on    = [aws_securityhub_account.paycore]
}

resource "aws_securityhub_standards_subscription" "aws_foundational" {
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.name}::standards/aws-foundational-security-best-practices/v/1.0.0"
  depends_on    = [aws_securityhub_account.paycore]
}

# -----------------------------------------------------------------------------
# CloudWatch Alarms — detect security events
# -----------------------------------------------------------------------------

# Alarm: root account login
resource "aws_cloudwatch_metric_alarm" "root_login" {
  alarm_name          = "${var.project_name}-root-login-alarm"
  alarm_description   = "PCI-DSS Req 8 — Alert when root account is used"
  metric_name         = "RootAccountUsage"
  namespace           = "CloudTrailMetrics"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  alarm_actions       = var.alarm_sns_arns

  tags = var.tags
}

# Alarm: unauthorized API calls
resource "aws_cloudwatch_metric_alarm" "unauthorized_api_calls" {
  alarm_name          = "${var.project_name}-unauthorized-api-calls"
  alarm_description   = "PCI-DSS Req 10 — Alert on unauthorized API calls"
  metric_name         = "UnauthorizedAttemptCount"
  namespace           = "CloudTrailMetrics"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  alarm_actions       = var.alarm_sns_arns

  tags = var.tags
}
