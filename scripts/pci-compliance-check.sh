#!/usr/bin/env bash
# =============================================================================
# PayCore — PCI-DSS Pre-Deployment Compliance Check
# Validates that required security controls exist in Terraform code
# before any apply is permitted. Called by both Jenkins and GitHub Actions.
# Exit code 0 = all checks pass, 1 = one or more checks failed (blocks deploy)
# =============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

PASS=0
FAIL=0
WARNINGS=0

pass() { echo -e "${GREEN}[PASS]${NC} $1"; ((PASS++)); }
fail() { echo -e "${RED}[FAIL]${NC} $1"; ((FAIL++)); }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; ((WARNINGS++)); }

echo ""
echo "============================================================"
echo "  PayCore PCI-DSS Compliance Pre-Deployment Check"
echo "  $(date)"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 1 — Network Controls
# -----------------------------------------------------------------------------
echo "--- Req 1: Network Segmentation ---"

if grep -r "aws_network_acl" modules/networking/ --include="*.tf" -q; then
  pass "Network ACLs defined"
else
  fail "No Network ACLs found — PCI-DSS Req 1 violation"
fi

if grep -r "deny" modules/networking/ --include="*.tf" -q; then
  pass "Deny rules present in network config"
else
  fail "No deny rules found in networking module"
fi

if grep -r "aws_vpc_endpoint" modules/zero-trust/ --include="*.tf" -q; then
  pass "VPC endpoints defined (traffic stays on AWS backbone)"
else
  warn "No VPC endpoints found — traffic may traverse internet"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 3 — Protect Stored Data
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 3: Encryption at Rest ---"

if grep -r "storage_encrypted.*=.*true" modules/database/ --include="*.tf" -q; then
  pass "RDS storage encryption enabled"
else
  fail "RDS storage encryption NOT enabled — PCI-DSS Req 3.4 violation"
fi

if grep -r "at_rest_encryption_enabled.*=.*true" modules/database/ --include="*.tf" -q; then
  pass "ElastiCache encryption at rest enabled"
else
  fail "ElastiCache encryption at rest NOT enabled"
fi

if grep -r "enable_key_rotation.*=.*true" modules/ --include="*.tf" -q; then
  pass "KMS key rotation enabled"
else
  fail "KMS key rotation NOT enabled — PCI-DSS Req 3.6 violation"
fi

if grep -r "aws_kms_key" modules/ --include="*.tf" -q; then
  pass "Customer Managed Keys (CMK) defined"
else
  fail "No KMS CMKs found — using AWS managed keys only"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 4 — Encrypt Transmission
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 4: Encryption in Transit ---"

if grep -r "transit_encryption_enabled.*=.*true" modules/database/ --include="*.tf" -q; then
  pass "ElastiCache transit encryption enabled"
else
  fail "ElastiCache transit encryption NOT enabled — PCI-DSS Req 4 violation"
fi

if grep -r "require_secure_transport.*ON" modules/database/ --include="*.tf" -q; then
  pass "Aurora requires TLS connections"
else
  fail "Aurora does not enforce TLS — PCI-DSS Req 4 violation"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 6 — Secure Systems
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 6: WAF Protection ---"

if grep -r "aws_wafv2_web_acl" modules/api-gateway/ --include="*.tf" -q; then
  pass "WAF Web ACL defined"
else
  fail "No WAF found — PCI-DSS Req 6.4 violation"
fi

if grep -r "AWSManagedRulesCommonRuleSet" modules/api-gateway/ --include="*.tf" -q; then
  pass "OWASP core rule set attached to WAF"
else
  fail "OWASP managed rules NOT attached to WAF"
fi

if grep -r "rate_based_statement" modules/api-gateway/ --include="*.tf" -q; then
  pass "Rate limiting configured on WAF"
else
  warn "No rate limiting found on WAF"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 7 — Least Privilege
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 7: Least Privilege IAM ---"

if grep -r "AssumeRoleWithWebIdentity" modules/eks/ --include="*.tf" -q; then
  pass "IRSA configured — no static credentials in cluster"
else
  fail "No IRSA found — static credentials may be in use"
fi

if grep -r "sensitive.*=.*true" modules/ --include="*.tf" -q; then
  pass "Sensitive variables marked as sensitive"
else
  warn "No sensitive variable flags found"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 10 — Audit Logging
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 10: Audit Logging ---"

if grep -r "aws_cloudtrail" modules/compliance/ --include="*.tf" -q; then
  pass "CloudTrail defined"
else
  fail "No CloudTrail found — PCI-DSS Req 10 violation"
fi

if grep -r "is_multi_region_trail.*=.*true" modules/compliance/ --include="*.tf" -q; then
  pass "CloudTrail is multi-region"
else
  fail "CloudTrail is single-region only — misses cross-region events"
fi

if grep -r "enable_log_file_validation.*=.*true" modules/compliance/ --include="*.tf" -q; then
  pass "CloudTrail log file validation enabled (tamper detection)"
else
  fail "CloudTrail log file validation NOT enabled"
fi

if grep -r "COMPLIANCE" modules/compliance/ --include="*.tf" -q; then
  pass "S3 Object Lock COMPLIANCE mode — tamper-proof audit logs"
else
  fail "No S3 Object Lock COMPLIANCE mode — logs can be deleted"
fi

if grep -r "aws_flow_log" modules/networking/ --include="*.tf" -q; then
  pass "VPC Flow Logs enabled"
else
  fail "No VPC Flow Logs — PCI-DSS Req 10.8 violation"
fi

# -----------------------------------------------------------------------------
# PCI-DSS Requirement 11 — Security Testing
# -----------------------------------------------------------------------------
echo ""
echo "--- Req 11: Security Scanning ---"

if [ -f ".tfsec.yml" ]; then
  pass "tfsec configuration file present"
else
  warn ".tfsec.yml not found"
fi

if [ -f ".pre-commit-config.yaml" ]; then
  pass "Pre-commit hooks configured"
else
  warn ".pre-commit-config.yaml not found"
fi

# -----------------------------------------------------------------------------
# Secrets — ensure no plaintext secrets in code
# -----------------------------------------------------------------------------
echo ""
echo "--- Secrets Hygiene ---"

if grep -r "password\s*=\s*\"[^\"]\{4,\}\"" modules/ --include="*.tf" -q 2>/dev/null; then
  fail "Potential hardcoded password found in modules — CRITICAL"
else
  pass "No hardcoded passwords detected in modules"
fi

if grep -r "REPLACE_ME" environments/ --include="*.tf" -q 2>/dev/null; then
  warn "Placeholder value REPLACE_ME still present in environments"
fi

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Results: ${PASS} passed | ${FAIL} failed | ${WARNINGS} warnings"
echo "============================================================"

if [ "$FAIL" -gt 0 ]; then
  echo -e "${RED}COMPLIANCE GATE FAILED — deployment blocked${NC}"
  echo "Fix all FAIL items before deploying to any environment."
  exit 1
else
  echo -e "${GREEN}ALL CHECKS PASSED — deployment approved${NC}"
  exit 0
fi
