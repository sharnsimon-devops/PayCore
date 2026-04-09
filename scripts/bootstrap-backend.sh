#!/usr/bin/env bash
# =============================================================================
# PayCore — Bootstrap Remote State Backend
# Run this ONCE before your first terraform init.
# Creates the S3 bucket and DynamoDB table that store Terraform state.
# These resources are created with the AWS CLI (not Terraform) to avoid
# the chicken-and-egg problem of needing state to manage state.
# =============================================================================

set -euo pipefail

REGION="us-east-1"
BUCKET_NAME="paycore-terraform-state"
DYNAMODB_TABLE="paycore-terraform-lock"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

echo "============================================================"
echo "  PayCore — Bootstrapping Terraform Remote State"
echo "  Account : $ACCOUNT_ID"
echo "  Region  : $REGION"
echo "  Bucket  : $BUCKET_NAME"
echo "  DynamoDB: $DYNAMODB_TABLE"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------------
# S3 Bucket
# -----------------------------------------------------------------------------
echo "--> Creating S3 bucket..."

if aws s3api head-bucket --bucket "$BUCKET_NAME" 2>/dev/null; then
  echo "    Bucket already exists, skipping creation."
else
  if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket \
      --bucket "$BUCKET_NAME" \
      --region "$REGION"
  else
    aws s3api create-bucket \
      --bucket "$BUCKET_NAME" \
      --region "$REGION" \
      --create-bucket-configuration LocationConstraint="$REGION"
  fi
  echo "    Bucket created."
fi

echo "--> Enabling bucket versioning..."
aws s3api put-bucket-versioning \
  --bucket "$BUCKET_NAME" \
  --versioning-configuration Status=Enabled

echo "--> Enabling bucket encryption..."
aws s3api put-bucket-encryption \
  --bucket "$BUCKET_NAME" \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {
        "SSEAlgorithm": "AES256"
      },
      "BucketKeyEnabled": true
    }]
  }'

echo "--> Blocking all public access on state bucket..."
aws s3api put-public-access-block \
  --bucket "$BUCKET_NAME" \
  --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

echo "--> Applying bucket policy (deny non-TLS access)..."
aws s3api put-bucket-policy \
  --bucket "$BUCKET_NAME" \
  --policy "{
    \"Version\": \"2012-10-17\",
    \"Statement\": [{
      \"Sid\": \"DenyHTTP\",
      \"Effect\": \"Deny\",
      \"Principal\": \"*\",
      \"Action\": \"s3:*\",
      \"Resource\": [
        \"arn:aws:s3:::${BUCKET_NAME}\",
        \"arn:aws:s3:::${BUCKET_NAME}/*\"
      ],
      \"Condition\": {
        \"Bool\": { \"aws:SecureTransport\": \"false\" }
      }
    }]
  }"

# -----------------------------------------------------------------------------
# DynamoDB Table for State Locking
# -----------------------------------------------------------------------------
echo ""
echo "--> Creating DynamoDB lock table..."

if aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$REGION" 2>/dev/null; then
  echo "    Table already exists, skipping creation."
else
  aws dynamodb create-table \
    --table-name "$DYNAMODB_TABLE" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region "$REGION"

  echo "--> Waiting for DynamoDB table to become active..."
  aws dynamodb wait table-exists \
    --table-name "$DYNAMODB_TABLE" \
    --region "$REGION"
  echo "    Table active."
fi

# -----------------------------------------------------------------------------
# Done
# -----------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Bootstrap complete!"
echo ""
echo "  Next steps:"
echo "  1. cd environments/dev"
echo "  2. terraform init"
echo "  3. export TF_VAR_db_master_username=paycoreAdmin"
echo "  4. export TF_VAR_db_master_password=YourStr0ngPassword!"
echo "  5. terraform plan"
echo "  6. terraform apply"
echo "============================================================"
