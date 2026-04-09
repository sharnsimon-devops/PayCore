# =============================================================================
# PayCore — Dev Remote State Backend
# S3 bucket + DynamoDB table must be created BEFORE running terraform init
# Run: scripts/bootstrap-backend.sh to create these resources
# =============================================================================

terraform {
  backend "s3" {
    bucket         = "paycore-terraform-state"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "paycore-terraform-lock"
    encrypt        = true
  }
}
