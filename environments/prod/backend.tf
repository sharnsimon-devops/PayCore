# =============================================================================
# PayCore — Prod Remote State Backend
# =============================================================================

terraform {
  backend "s3" {
    bucket         = "paycore-terraform-state"
    key            = "prod/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "paycore-terraform-lock"
    encrypt        = true
  }
}
