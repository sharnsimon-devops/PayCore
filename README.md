# PayCore — PCI-DSS Compliant Payment Microservices Infrastructure

> Zero-trust, audit-ready AWS EKS infrastructure for banking and payment systems.
> Compliance is not a checkbox here — it is enforced at the Terraform level before a single resource deploys.

---

## What PayCore Does

PayCore provisions a complete, production-grade AWS infrastructure for payment microservices. Every security control required by PCI-DSS is codified in Terraform so that compliance is the default state of the system, not something bolted on afterward.

| Problem | PayCore Solution |
|---|---|
| Payment APIs on shared infra | Isolated EKS namespaces + deny-all network policies |
| Secrets hardcoded in manifests | IRSA — pods get temporary AWS credentials, zero static keys |
| No network isolation | 3-tier VPC + NACLs + VPC endpoints (traffic never leaves AWS) |
| No audit trail | CloudTrail multi-region + 7yr S3 object lock (COMPLIANCE mode) |
| Downtime during deploys | Blue/green Jenkins pipeline with health gate before traffic switch |
| Dev team provisioning their own infra | All infra in Terraform, CI/CD blocks non-compliant configs |

---

## Architecture

```
Internet
    │ HTTPS only
    ▼
AWS WAF + Shield  ←── DDoS, OWASP top 10, rate limiting, SQLi
    │
API Gateway  ←── auth, throttling, usage plans, access logging
    │
Public Subnets (ALB)  ←── EKS ingress, multi-AZ
    │
Private Subnets (EKS)  ←── deny-all network policy, IRSA, KMS secrets
    │  payment namespace   │  transactions namespace
    │
Isolated Data Subnets  ←── no routing from internet
    │  Aurora MySQL (KMS)  │  ElastiCache Redis (KMS)  │  Secrets Manager
    │
Compliance Layer
    │  CloudTrail (all regions)  │  AWS Config (rules)  │  Security Hub (PCI-DSS standard)
```

---

## PCI-DSS Coverage

| Requirement | Control | Status |
|---|---|---|
| Req 1 — Network controls | 3-tier VPC, NACLs, deny-all K8s network policies | PASS |
| Req 3 — Protect stored data | KMS CMK on Aurora, ElastiCache, S3, EKS secrets | PASS |
| Req 4 — Encrypt transmission | TLS enforced at Aurora, Redis, API Gateway | PASS |
| Req 6 — Secure systems | WAF OWASP + SQLi + rate limiting | PASS |
| Req 7 — Least privilege | IRSA, scoped IAM policies, no wildcard actions | PASS |
| Req 8 — Access control | No shared accounts, IAM auth on all APIs | PASS |
| Req 10 — Audit logging | CloudTrail multi-region, VPC Flow Logs, 7yr S3 object lock | PASS |
| Req 11 — Security testing | tfsec + checkov in CI/CD, compliance gate blocks deploys | PASS |

---

## Project Structure

```
paycore/
├── modules/
│   ├── networking/       # VPC, 3-tier subnets, NACLs, VPC Flow Logs
│   ├── eks/              # EKS cluster, node groups, OIDC, IRSA roles
│   ├── api-gateway/      # API Gateway, WAF Web ACL, usage plans
│   ├── database/         # Aurora MySQL encrypted, ElastiCache Redis
│   ├── secrets/          # Secrets Manager + KMS CMK + rotation
│   ├── compliance/       # CloudTrail, Config rules, Security Hub
│   └── zero-trust/       # VPC endpoints, ALB security group
│
├── kubernetes/
│   ├── namespaces/       # payment and transactions namespace manifests
│   └── network-policies/ # deny-all baseline, allow-payment, allow-transactions
│
├── environments/
│   ├── dev/              # Dev wiring: smaller instances, single NAT, 1yr retention
│   └── prod/             # Prod wiring: HA, Multi-AZ, 7yr retention, deletion protection
│
├── ci-cd/
│   ├── Jenkinsfile        # Blue/green pipeline with compliance gate
│   └── .github/workflows/terraform.yml  # GitHub Actions alternative
│
├── scripts/
│   ├── bootstrap-backend.sh     # Creates S3 + DynamoDB for remote state
│   ├── pci-compliance-check.sh  # Pre-deploy compliance gate
│   └── health-check.sh          # Post-deploy health verification
│
├── .tfsec.yml
├── .pre-commit-config.yaml
├── .gitignore
└── README.md
```

---

## Prerequisites

| Tool | Version | Install |
|---|---|---|
| Terraform | >= 1.6.0 | `brew install terraform` or [tfenv](https://github.com/tfutils/tfenv) |
| AWS CLI | >= 2.0 | `curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o awscliv2.zip` |
| kubectl | >= 1.29 | `curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"` |
| eksctl | >= 0.170 | `curl --silent --location "https://github.com/eksctl-io/eksctl/releases/latest/download/eksctl_Linux_amd64.tar.gz"` |
| tfsec | latest | `curl -s https://raw.githubusercontent.com/aquasecurity/tfsec/master/scripts/install_linux.sh \| bash` |
| checkov | latest | `pip install checkov --break-system-packages` |
| helm | >= 3.0 | `curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 \| bash` |

AWS account requirements:
- IAM user or role with `AdministratorAccess` (scope down after initial setup)
- AWS CLI configured: `aws configure`
- Verify: `aws sts get-caller-identity`

---

## How to Deploy

### Step 1 — Bootstrap Remote State (once only)

```bash
chmod +x scripts/bootstrap-backend.sh
./scripts/bootstrap-backend.sh
```

This creates the S3 bucket and DynamoDB table that store Terraform state.

### Step 2 — Set Sensitive Variables

Never put secrets in `.tfvars`. Use environment variables:

```bash
export TF_VAR_db_master_username="paycoreAdmin"
export TF_VAR_db_master_password="YourStr0ngP@ssword1"
export TF_VAR_payment_api_key_value="sk_test_your_key_here"
```

### Step 3 — Deploy Dev Environment

```bash
cd environments/dev
terraform init
terraform plan
terraform apply
```

### Step 4 — Connect kubectl to the Cluster

```bash
aws eks update-kubeconfig \
  --region us-east-1 \
  --name paycore-cluster
```

### Step 5 — Apply Kubernetes Manifests

```bash
kubectl apply -f kubernetes/namespaces/
kubectl apply -f kubernetes/network-policies/
```

### Step 6 — Verify Compliance

```bash
./scripts/pci-compliance-check.sh
```

### Step 7 — Deploy Prod Environment

```bash
cd environments/prod
terraform init
terraform plan
terraform apply
```

---

## Dev vs Prod Comparison

| Resource | Dev | Prod |
|---|---|---|
| EKS node type | t3.medium | t3.large |
| EKS min nodes | 2 | 3 |
| Aurora instance | db.t3.medium | db.r6g.large |
| Aurora instances | 1 (writer only) | 2 (writer + reader) |
| Aurora Multi-AZ | No | Yes |
| Aurora deletion protection | Off | On |
| Redis replicas | 1 | 2 |
| NAT Gateway | Single (cost saving) | Per-AZ (HA) |
| Audit log retention | 1 year | 7 years |
| S3 Object Lock | COMPLIANCE mode | COMPLIANCE mode |
| WAF rules | Core + rate limit | Core + SQLi + bad inputs |
| KMS key rotation | Enabled | Enabled |
| Secret rotation | Disabled | Enabled (30 days) |

---

## Security Design

### Zero Static Credentials

EKS pods never hold AWS access keys. IRSA (IAM Roles for Service Accounts) works by:

1. EKS creates an OIDC provider for the cluster
2. Each service account is bound to a scoped IAM role via a trust policy
3. The pod assumes that role using a projected service account token
4. AWS STS validates the token and returns temporary credentials

The payment service can only call `secretsmanager:GetSecretValue` on its own secrets and `kms:Decrypt` with its own key. Nothing else.

### Network Segmentation

Three subnet tiers with no cross-tier routing by default:

- Public subnets: ALB only, no EKS nodes, no databases
- Private subnets: EKS nodes, no internet-routable IPs, outbound via NAT
- Data subnets: Aurora and Redis only, no route to internet, no route from public

Kubernetes network policies add a second layer: every pod starts with deny-all and must be explicitly allowed to communicate with anything.

### Encryption Everywhere

| Data | Encryption | Key |
|---|---|---|
| Aurora storage | AES-256 | KMS CMK (auto-rotates) |
| Aurora transit | TLS (enforced at DB level) | ACM |
| ElastiCache storage | AES-256 | KMS CMK |
| ElastiCache transit | TLS | ACM |
| EKS secrets | Envelope encryption | KMS CMK |
| EKS node volumes | AES-256 | KMS CMK |
| S3 audit logs | SSE-KMS | KMS CMK |
| Secrets Manager | AES-256 | KMS CMK |

### Audit Trail

CloudTrail logs every AWS API call to an S3 bucket with:
- Object Lock in COMPLIANCE mode (7 years in prod) — not even root can delete logs
- Log file validation enabled — any tampering is detectable
- KMS encryption on the bucket

---

## CI/CD Pipeline

The Jenkins pipeline enforces a strict gate order. No stage can proceed until the previous one passes:

```
Security Scan (tfsec + checkov)
    ↓ [any HIGH or CRITICAL = abort]
PCI-DSS Compliance Gate (pci-compliance-check.sh)
    ↓ [any FAIL = abort]
Terraform Validate
    ↓
Terraform Plan
    ↓
Deploy Green Environment
    ↓
Health Check (health-check.sh)
    ↓ [any failure = abort, blue stays active]
Manual Approval (prod only)
    ↓
Switch Traffic
    ↓
Generate Compliance Report
```

The blue environment stays live until the health check on green passes. Traffic is only switched after manual approval on the main branch.

---

## Running Security Scans Locally

```bash
# tfsec — Terraform static analysis
tfsec . --minimum-severity HIGH

# checkov — policy as code
checkov --directory . --framework terraform

# Run the compliance gate manually
./scripts/pci-compliance-check.sh

# Generate module documentation
terraform-docs markdown table modules/networking/
terraform-docs markdown table modules/eks/
terraform-docs markdown table modules/database/
```

---

## Generating the Compliance Report

After a successful `terraform apply`, the compliance report is automatically included in the outputs:

```bash
cd environments/dev
terraform output pci_dss_compliance_report
```

Output:

```
{
  "environment" = "dev"
  "overall_compliance_score" = "100%"
  "pci_req_1_network_segmentation" = "PASS — 3-tier VPC, NACLs, deny-all default"
  "pci_req_10_audit_logging" = "PASS — CloudTrail all regions, VPC Flow Logs"
  "pci_req_11_security_scanning" = "PASS — tfsec + checkov in CI/CD pipeline"
  "pci_req_3_encrypted_storage" = "PASS — Aurora KMS CMK, EKS secrets encrypted"
  "pci_req_4_encrypted_transit" = "PASS — TLS enforced, HTTPS-only API Gateway"
  "pci_req_6_waf_protection" = "PASS — WAF OWASP ruleset + rate limiting"
  "pci_req_7_least_privilege_iam" = "PASS — IRSA, no static credentials in cluster"
  "pci_req_8_mfa_access_control" = "PASS — AWS IAM, no shared accounts"
}
```

---

## Teardown

Dev environment (safe to destroy):

```bash
cd environments/dev
terraform destroy
```

Prod environment (deletion protection must be disabled first):

```bash
# Step 1: disable deletion protection in variables.tf, then:
cd environments/prod
terraform apply -target=module.database  # apply the deletion_protection=false change
terraform destroy
```

The remote state S3 bucket and DynamoDB table are not managed by Terraform — delete them manually via the AWS console or CLI if you want to fully clean up.

---

## Module Documentation

### networking

| Variable | Description | Default |
|---|---|---|
| `vpc_cidr` | CIDR block for the VPC | `10.0.0.0/16` |
| `availability_zones` | List of AZs | `["us-east-1a", "us-east-1b"]` |
| `single_nat_gateway` | Use single NAT (dev) vs per-AZ (prod) | `true` |
| `flow_log_retention_days` | CloudWatch retention for flow logs | `90` |

### eks

| Variable | Description | Default |
|---|---|---|
| `kubernetes_version` | EKS cluster version | `1.29` |
| `node_instance_type` | EC2 instance type for nodes | `t3.medium` |
| `node_desired_count` | Desired node count | `2` |

### api-gateway

| Variable | Description | Default |
|---|---|---|
| `waf_rate_limit` | Requests per IP per 5 min before block | `100` |
| `api_burst_limit` | Burst limit (req/s spike) | `50` |
| `api_rate_limit` | Steady-state rate limit (req/s) | `25` |

### database

| Variable | Description | Default |
|---|---|---|
| `aurora_instance_class` | RDS instance type | `db.t3.medium` |
| `aurora_instance_count` | Number of Aurora instances | `1` |
| `backup_retention_days` | Aurora backup window | `7` |
| `deletion_protection` | Prevent accidental destroy | `false` |

---

*PayCore — Built to demonstrate senior-level DevOps engineering: security-first IaC, zero-trust networking, PCI-DSS compliance baked in from line one.*
