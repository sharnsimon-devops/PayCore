#!/usr/bin/env bash
# =============================================================================
# PayCore — Post-Deployment Health Check
# Verifies all critical endpoints and services are responding
# before traffic is switched in the blue/green pipeline
# =============================================================================

set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

PASS=0
FAIL=0
MAX_RETRIES=5
RETRY_DELAY=10

pass() { echo -e "${GREEN}[OK]${NC} $1"; ((PASS++)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; ((FAIL++)); }

retry() {
  local cmd="$1"
  local description="$2"
  local attempt=1

  while [ $attempt -le $MAX_RETRIES ]; do
    if eval "$cmd" &>/dev/null; then
      pass "$description"
      return 0
    fi
    echo "  Attempt $attempt/$MAX_RETRIES failed, retrying in ${RETRY_DELAY}s..."
    sleep $RETRY_DELAY
    ((attempt++))
  done

  fail "$description (all $MAX_RETRIES attempts failed)"
  return 1
}

echo ""
echo "============================================================"
echo "  PayCore Health Check"
echo "  $(date)"
echo "============================================================"
echo ""

# Pull outputs from Terraform
API_URL=$(terraform output -raw api_gateway_invoke_url 2>/dev/null || echo "")
EKS_CLUSTER=$(terraform output -raw eks_cluster_name 2>/dev/null || echo "")

# -----------------------------------------------------------------------------
# EKS Cluster Health
# -----------------------------------------------------------------------------
echo "--- EKS Cluster ---"

if [ -n "$EKS_CLUSTER" ]; then
  retry "aws eks describe-cluster --name $EKS_CLUSTER --query 'cluster.status' --output text | grep -q ACTIVE" \
    "EKS cluster is ACTIVE"

  retry "kubectl get nodes --no-headers | grep -q Ready" \
    "EKS nodes are Ready"

  retry "kubectl get pods -n payment --no-headers | grep -v Terminating | grep -q Running" \
    "Payment service pods are Running"

  retry "kubectl get pods -n transactions --no-headers | grep -v Terminating | grep -q Running" \
    "Transaction service pods are Running"
else
  fail "Could not retrieve EKS cluster name from Terraform outputs"
fi

# -----------------------------------------------------------------------------
# Network Policies
# -----------------------------------------------------------------------------
echo ""
echo "--- Network Policies ---"

NP_COUNT=$(kubectl get networkpolicies --all-namespaces --no-headers 2>/dev/null | wc -l || echo "0")
if [ "$NP_COUNT" -gt 0 ]; then
  pass "Network policies applied ($NP_COUNT found)"
else
  fail "No network policies found — zero-trust baseline missing"
fi

# Verify deny-all exists in payment namespace
if kubectl get networkpolicy deny-all -n payment &>/dev/null; then
  pass "deny-all network policy present in payment namespace"
else
  fail "deny-all network policy MISSING from payment namespace"
fi

# Verify deny-all exists in transactions namespace
if kubectl get networkpolicy deny-all -n transactions &>/dev/null; then
  pass "deny-all network policy present in transactions namespace"
else
  fail "deny-all network policy MISSING from transactions namespace"
fi

# -----------------------------------------------------------------------------
# API Gateway
# -----------------------------------------------------------------------------
echo ""
echo "--- API Gateway ---"

if [ -n "$API_URL" ]; then
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
    --max-time 10 \
    "${API_URL}/payments" 2>/dev/null || echo "000")

  # 403 = WAF or auth blocking (expected without valid API key) = gateway is up
  # 200 = healthy
  if [[ "$HTTP_CODE" =~ ^(200|403|401)$ ]]; then
    pass "API Gateway responding (HTTP $HTTP_CODE)"
  else
    fail "API Gateway not responding (HTTP $HTTP_CODE)"
  fi
else
  fail "Could not retrieve API Gateway URL from Terraform outputs"
fi

# -----------------------------------------------------------------------------
# AWS Services
# -----------------------------------------------------------------------------
echo ""
echo "--- AWS Services ---"

# CloudTrail
TRAIL_STATUS=$(aws cloudtrail get-trail-status \
  --name "paycore-trail" \
  --query 'IsLogging' \
  --output text 2>/dev/null || echo "false")

if [ "$TRAIL_STATUS" = "True" ]; then
  pass "CloudTrail is logging"
else
  fail "CloudTrail is NOT logging"
fi

# Config Recorder
CONFIG_STATUS=$(aws configservice describe-configuration-recorder-status \
  --query 'ConfigurationRecordersStatus[0].recording' \
  --output text 2>/dev/null || echo "false")

if [ "$CONFIG_STATUS" = "True" ]; then
  pass "AWS Config recorder is running"
else
  fail "AWS Config recorder is NOT running"
fi

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Health Check Results: ${PASS} passed | ${FAIL} failed"
echo "============================================================"

if [ "$FAIL" -gt 0 ]; then
  echo -e "${RED}HEALTH CHECK FAILED — traffic switch aborted${NC}"
  echo "Blue environment remains active. Investigate failures above."
  exit 1
else
  echo -e "${GREEN}ALL CHECKS PASSED — safe to switch traffic to green${NC}"
  exit 0
fi
