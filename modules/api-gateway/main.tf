# =============================================================================
# PayCore — API Gateway + WAF Module
# Creates: WAF Web ACL, API Gateway REST API, usage plans, throttling,
#          WAF association, CloudWatch logging
# PCI-DSS: Requirement 6.4 — Web-facing application protection
# =============================================================================

# -----------------------------------------------------------------------------
# WAF Web ACL
# -----------------------------------------------------------------------------
resource "aws_wafv2_web_acl" "paycore" {
  name        = "${var.project_name}-waf"
  description = "WAF rules for PayCore payment API — PCI-DSS Req 6.4"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  # Rule 1 — AWS Managed Core Rule Set (OWASP Top 10)
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 1

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "CommonRuleSet"
      sampled_requests_enabled   = true
    }
  }

  # Rule 2 — AWS Managed Known Bad Inputs (SQLi, XSS, etc.)
  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 2

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "KnownBadInputs"
      sampled_requests_enabled   = true
    }
  }

  # Rule 3 — Rate Limiting (prevents credential stuffing)
  rule {
    name     = "RateLimitPaymentAPI"
    priority = 3

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = var.waf_rate_limit
        aggregate_key_type = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "RateLimit"
      sampled_requests_enabled   = true
    }
  }

  # Rule 4 — SQL Injection Protection
  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 4

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesSQLiRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "SQLiProtection"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "PayCoreWAF"
    sampled_requests_enabled   = true
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-waf"
  })
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group for WAF
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "waf" {
  # WAF log group names MUST start with aws-waf-logs-
  name              = "aws-waf-logs-${var.project_name}"
  retention_in_days = var.waf_log_retention_days

  tags = var.tags
}

resource "aws_wafv2_web_acl_logging_configuration" "paycore" {
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]
  resource_arn            = aws_wafv2_web_acl.paycore.arn
}

# -----------------------------------------------------------------------------
# API Gateway REST API
# -----------------------------------------------------------------------------
resource "aws_api_gateway_rest_api" "paycore" {
  name        = "${var.project_name}-api"
  description = "PayCore payment microservices API — PCI-DSS compliant"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = var.tags
}

# /payments resource
resource "aws_api_gateway_resource" "payments" {
  rest_api_id = aws_api_gateway_rest_api.paycore.id
  parent_id   = aws_api_gateway_rest_api.paycore.root_resource_id
  path_part   = "payments"
}

# /transactions resource
resource "aws_api_gateway_resource" "transactions" {
  rest_api_id = aws_api_gateway_rest_api.paycore.id
  parent_id   = aws_api_gateway_rest_api.paycore.root_resource_id
  path_part   = "transactions"
}

# POST /payments method
resource "aws_api_gateway_method" "payments_post" {
  rest_api_id      = aws_api_gateway_rest_api.paycore.id
  resource_id      = aws_api_gateway_resource.payments.id
  http_method      = "POST"
  authorization    = "AWS_IAM" # IAM auth required — no anonymous access
  api_key_required = true
}

# POST /transactions method
resource "aws_api_gateway_method" "transactions_post" {
  rest_api_id      = aws_api_gateway_rest_api.paycore.id
  resource_id      = aws_api_gateway_resource.transactions.id
  http_method      = "POST"
  authorization    = "AWS_IAM"
  api_key_required = true
}

# -----------------------------------------------------------------------------
# API Gateway Deployment + Stage
# -----------------------------------------------------------------------------
resource "aws_api_gateway_deployment" "paycore" {
  rest_api_id = aws_api_gateway_rest_api.paycore.id

  depends_on = [
    aws_api_gateway_method.payments_post,
    aws_api_gateway_method.transactions_post,
  ]

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "paycore" {
  deployment_id = aws_api_gateway_deployment.paycore.id
  rest_api_id   = aws_api_gateway_rest_api.paycore.id
  stage_name    = var.environment

  # Enable access logging — PCI-DSS Requirement 10
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn
  }

  xray_tracing_enabled = true

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "api_gateway" {
  name              = "/aws/apigateway/${var.project_name}"
  retention_in_days = var.waf_log_retention_days

  tags = var.tags
}

# Enforce HTTPS-only — PCI-DSS Requirement 4
resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.paycore.id
  stage_name  = aws_api_gateway_stage.paycore.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = true
    logging_level          = "INFO"
    data_trace_enabled     = false # Do NOT log request bodies (contains card data)
    throttling_burst_limit = var.api_burst_limit
    throttling_rate_limit  = var.api_rate_limit
  }
}

# -----------------------------------------------------------------------------
# Attach WAF to API Gateway Stage
# -----------------------------------------------------------------------------
resource "aws_wafv2_web_acl_association" "api_gateway" {
  resource_arn = aws_api_gateway_stage.paycore.arn
  web_acl_arn  = aws_wafv2_web_acl.paycore.arn
}

# -----------------------------------------------------------------------------
# API Key + Usage Plan (throttling per consumer)
# -----------------------------------------------------------------------------
resource "aws_api_gateway_api_key" "paycore" {
  name = "${var.project_name}-api-key"
  tags = var.tags
}

resource "aws_api_gateway_usage_plan" "paycore" {
  name        = "${var.project_name}-usage-plan"
  description = "PayCore API usage plan with throttling"

  api_stages {
    api_id = aws_api_gateway_rest_api.paycore.id
    stage  = aws_api_gateway_stage.paycore.stage_name
  }

  throttle_settings {
    burst_limit = var.api_burst_limit
    rate_limit  = var.api_rate_limit
  }

  quota_settings {
    limit  = var.api_quota_limit
    period = "DAY"
  }
}

resource "aws_api_gateway_usage_plan_key" "paycore" {
  key_id        = aws_api_gateway_api_key.paycore.id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.paycore.id
}
