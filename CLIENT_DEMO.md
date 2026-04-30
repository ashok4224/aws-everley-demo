# Everley Insurance — AWS Cloud Infrastructure
## Full Project Documentation

| | |
|---|---|
| **Date** | April 30, 2026 |
| **Prepared for** | Everley Insurance |
| **Prepared by** | Cloud Infrastructure Team |
| **AWS Account** | 803103365620 |
| **AWS Region** | us-east-1 (N. Virginia) |
| **GitHub Repository** | github.com/ashok4224/aws-everley-demo |
| **Current Environment** | Development (dev) |

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [Business Problem Being Solved](#2-business-problem-being-solved)
3. [Solution Architecture](#3-solution-architecture)
4. [Infrastructure Provisioned (Terraform)](#4-infrastructure-provisioned-terraform)
5. [Security Enforcement — 4 Layers](#5-security-enforcement--4-layers)
6. [Everley Policy Framework — Complete Reference](#6-everley-policy-framework--complete-reference)
7. [CI/CD Pipeline — Every Commit is Gated](#7-cicd-pipeline--every-commit-is-gated)
8. [Compliance Coverage](#8-compliance-coverage)
9. [Secrets & Credentials Management](#9-secrets--credentials-management)
10. [Monitoring & Operational Visibility](#10-monitoring--operational-visibility)
11. [Environment Configuration](#11-environment-configuration)
12. [Project File Structure](#12-project-file-structure)
13. [Deployment Summary — What Was Built](#13-deployment-summary--what-was-built)
14. [Roadmap — Staging & Production](#14-roadmap--staging--production)

---

## 1. Executive Summary

This project delivers a **production-grade, compliance-enforced, fully automated 3-tier AWS infrastructure** for Everley Insurance.

Every AWS resource is defined as code, version-controlled in Git, and subject to **automated policy enforcement** on every single change before it can reach AWS. Everley's own compliance rules — 13 policies in total — are written as executable code and enforced automatically in the deployment pipeline. No human review step is required to catch violations; the pipeline catches them first.

**The result:** Everley can deploy infrastructure changes quickly, without trading off security or compliance. Developers move at speed; the policies are the guardrail.

---

## 2. Business Problem Being Solved

Everley Insurance operates in a heavily regulated industry. Three things create pressure simultaneously:

**Regulatory pressure** — SOC 2, PCI DSS, and HIPAA auditors require evidence that security controls exist and are enforced consistently. "We have a policy document" is not evidence. Automated enforcement with a Git audit trail is.

**Data sensitivity** — Customer records (personal details, claims history, financial data) are a high-value target. A breach is not just a fine — it is a potential loss of operating licence and irreparable damage to brand trust in an industry where trust is the product.

**Speed vs. control tension** — Business teams want new environments and features fast. Security teams need to ensure nothing slips through. Without automation, these goals conflict. With this system, compliance enforcement is invisible to developers — it runs automatically in the background on every commit.

---

## 3. Solution Architecture

### Architecture Overview

```
                    +--------------------------------------------------+
                    |              AWS -- us-east-1                    |
                    |                                                  |
  Internet --- HTTPS/HTTP --->  +----------------------------------+   |
                    |           |  WEB TIER -- Public Subnets      |   |
                    |           |  10.0.1.0/24  (us-east-1a)      |   |
                    |           |  10.0.2.0/24  (us-east-1b)      |   |
                    |           |  Web SG: ports 80, 443 only      |   |
                    |           +----------------+-----------------+   |
                    |                            | Port 8080/443        |
                    |           +----------------v-----------------+   |
                    |           |  APP TIER -- Private Subnets     |   |
                    |           |  10.0.10.0/24 (us-east-1a)      |   |
                    |           |  10.0.11.0/24 (us-east-1b)      |   |
                    |           |  App SG: from Web SG only        |   |
                    |           +----------------+-----------------+   |
                    |                            | MySQL Port 3306      |
                    |           +----------------v-----------------+   |
                    |           |  DB TIER -- Private Subnets      |   |
                    |           |  10.0.20.0/24 (us-east-1a)      |   |
                    |           |  10.0.21.0/24 (us-east-1b)      |   |
                    |           |  RDS MySQL 8.0 -- CMK Encrypted  |   |
                    |           |  DB SG: from App SG only         |   |
                    |           +----------------------------------+   |
                    |                                                  |
                    |  [NAT GW x2]          [VPC Flow Logs]           |
                    +--------------------------------------------------+

  State:   S3 (everley-terraform-state-803103365620) + DynamoDB (everley-terraform-locks)
  Secrets: AWS Secrets Manager (everley/dev/db-password)
  Auth:    GitHub Actions OIDC -> Terraform-Dev-Role (no static keys anywhere)
```

### Three-Tier Isolation Principle

- **Web Tier** is the only tier reachable from the internet (ports 80 and 443 only)
- **App Tier** only receives traffic from the Web Tier security group — direct internet access is impossible
- **DB Tier** only receives MySQL connections from the App Tier security group — no other traffic reaches it
- **NAT Gateways** allow private tiers outbound calls (software updates) without exposing inbound ports

If a web server is compromised, the attacker cannot reach the database directly. They must pivot through the App tier — a significantly harder attack chain.

---

## 4. Infrastructure Provisioned (Terraform)

### Module 1: VPC (`terraform/modules/vpc/`)

| Resource | Purpose |
|---|---|
| `aws_vpc` | Root isolated network, CIDR 10.0.0.0/16, DNS enabled |
| `aws_internet_gateway` | Controlled internet entry for web tier only |
| `aws_eip` x2 | Static IPs for NAT Gateways (one per AZ) |
| `aws_nat_gateway` x2 | One per AZ — private tiers reach internet for updates only |
| `aws_subnet` web x2 | Public, 10.0.1.0/24 + 10.0.2.0/24 |
| `aws_subnet` app x2 | Private, 10.0.10.0/24 + 10.0.11.0/24 |
| `aws_subnet` db x2 | Private, 10.0.20.0/24 + 10.0.21.0/24 — no internet route |
| `aws_route_table` public | Web tier routes to Internet Gateway |
| `aws_route_table` app x2 | App tier routes to NAT Gateway (per AZ) |
| `aws_route_table` db | DB tier — no 0.0.0.0/0 route (intentional) |
| `aws_flow_log` | Captures ALL VPC network traffic — EVERLEY-007 |
| `aws_cloudwatch_log_group` | Flow log destination, 30-day retention |
| `aws_network_acl` | Subnet-level stateless rules (defence in depth) |

### Module 2: Security Groups (`terraform/modules/security_groups/`)

| Security Group | Inbound | Outbound |
|---|---|---|
| **Web SG** | TCP 80 + 443 from 0.0.0.0/0 | To App SG only |
| **App SG** | TCP 8080 + 443 from Web SG ONLY | To DB SG (3306) only |
| **DB SG** | TCP 3306 from App SG ONLY | None |
| **Bastion SG** | TCP 22 from 10.0.0.0/8 only | Outbound only |

### Module 3: RDS Database (`terraform/modules/rds/`)

| Feature | Value | Everley Policy |
|---|---|---|
| Engine | MySQL 8.0 | — |
| Instance class | db.t3.micro (dev) | — |
| Storage encryption | true — mandatory | **EVERLEY-001** |
| KMS key | Customer-managed (aws_kms_key.rds) | **EVERLEY-009** |
| KMS key rotation | enable_key_rotation = true | **EVERLEY-008** |
| KMS deletion window | 30 days | — |
| Publicly accessible | false — mandatory | **EVERLEY-002** |
| Backup retention | 7 days minimum | **EVERLEY-003** |
| Multi-AZ | false in dev / required true in prod | **EVERLEY-004** |
| Deletion protection | false in dev / required in prod | **EVERLEY-003 ext.** |
| require_secure_transport | ON — SSL mandatory, plaintext rejected | EVERLEY-001 |
| local_infile | 0 — blocks CSV injection attacks | Security hardening |
| slow_query_log | 1 — queries over 2s logged | Operational |
| Enhanced monitoring | Every 60 seconds | Operational |
| Performance Insights | Enabled, KMS-encrypted, 7-day retention | Operational |
| CloudWatch alarm: CPU | Fires when CPU over 80% for 10 minutes | Operational |
| CloudWatch alarm: Storage | Fires when free space under 5 GB | Operational |
| copy_tags_to_snapshot | true | Governance |
| Auto minor version upgrade | true | Security patching |

---

## 5. Security Enforcement — 4 Layers

### Layer 1 — Network Architecture (always active)

The subnet and security group design makes certain attacks structurally impossible:

- The database has **no route to the internet** — its route table has no 0.0.0.0/0 entry at all
- Security group rules use **group-to-group references**, not CIDR ranges — even internal re-routing cannot bypass them
- Any attempt to open a sensitive port to 0.0.0.0/0 is caught by **EVERLEY-006** before the change deploys

### Layer 2 — Static Code Analysis: Checkov (before terraform plan)

Scans raw `.tf` files on every push. Fastest possible feedback to a developer.

**Built-in AWS checks (examples):**

| Check ID | What it verifies |
|---|---|
| CKV_AWS_16 | RDS storage_encrypted = true |
| CKV_AWS_17 | RDS publicly_accessible = false |
| CKV_AWS_133 | RDS backup retention > 0 |
| CKV_AWS_25 | No unrestricted SSH (port 22) |
| CKV_AWS_24 | No unrestricted RDP (port 3389) |

**Custom Everley Python policies (`policies/checkov/custom_policies/`):**

| ID | Check | Why a custom policy was needed |
|---|---|---|
| CKV_EVERLEY_1 | storage_encrypted = true AND kms_key_id explicitly set | Built-in only checks the boolean — CMK is not verified |
| CKV_EVERLEY_2 | All 5 required tags on 11 tracked resource types | No built-in check enforces Everley's tag schema |
| CKV_EVERLEY_3 | deletion_protection = true on prod RDS only | Environment-aware; dev is exempt, prod is not |

Results are uploaded to **GitHub Security tab** in SARIF format — visible without digging into pipeline logs.

### Layer 3 — Plan-time Evaluation: OPA (after terraform plan)

After Checkov passes, Terraform generates a plan JSON. OPA evaluates the **intended AWS state** against 10 Everley rules.

If violation_count > 0 — every violation message is printed with its policy ID and the pipeline exits non-zero. Deploy blocked.

### Layer 4 — Runtime Controls (baked into deployed resources)

| Control | How it works |
|---|---|
| No static AWS credentials | OIDC only — STS issues short-lived token per pipeline run |
| DB password never in code or logs | Secrets Manager + GitHub Actions secret, never printed |
| SSL enforced at DB engine level | require_secure_transport = ON rejects plaintext connections |
| CSV injection blocked at DB level | local_infile = 0 in parameter group |
| KMS key auto-rotation | AWS rotates key material annually |
| Network audit trail | VPC Flow Logs — 30-day retention in CloudWatch |
| Manual approval gate | tf-apply requires human click-to-approve — no fully automated deploy |

---

## 6. Everley Policy Framework — Complete Reference

### OPA Policies (`policies/opa/everley_insurance.rego`) — All 10

| ID | Category | Rule | What triggers FAIL |
|---|---|---|---|
| EVERLEY-001 | Encryption | RDS storage encryption | storage_encrypted != true |
| EVERLEY-002 | Network | RDS not publicly accessible | publicly_accessible == true |
| EVERLEY-003 | Backup/Recovery | Backup retention minimum | backup_retention_period < 7 days |
| EVERLEY-004 | High Availability | Multi-AZ in production | prod RDS with multi_az != true |
| EVERLEY-005 | Governance | Required tags on all resources | Any of 5 required tags missing on 8 resource types |
| EVERLEY-006 | Network | No unrestricted sensitive port access | 0.0.0.0/0 or ::/0 on ports 22, 3306, 5432, 1433, 6379, 27017, 9200, 8080, 8443 |
| EVERLEY-007 | Audit | VPC Flow Logs mandatory | VPC without a corresponding aws_flow_log resource in the plan |
| EVERLEY-008 | Cryptography | KMS key rotation | enable_key_rotation != true on any KMS key |
| EVERLEY-009 | Encryption | Customer-managed KMS key for RDS | No kms_key_id set (AWS-managed key is not accepted) |
| EVERLEY-010 | Network | No default VPC usage | Any aws_default_vpc resource in the plan |

### Custom Checkov Policies — All 3

| ID | File | Severity | Rule | Scope |
|---|---|---|---|---|
| CKV_EVERLEY_1 | CKV_EVERLEY_1.py | HIGH | RDS CMK — checks both storage_encrypted and kms_key_id | All environments |
| CKV_EVERLEY_2 | CKV_EVERLEY_2.py | MEDIUM | 5 required tags on 11 tracked resource types | All environments |
| CKV_EVERLEY_3 | CKV_EVERLEY_3.py | HIGH | RDS deletion_protection = true | Production only |

### Required Tags (EVERLEY-005 / CKV_EVERLEY_2)

All tracked resources must carry every one of these 5 tags:

| Tag | Dev value | Purpose |
|---|---|---|
| Company | Everley Insurance | Ownership identifier |
| Environment | dev / staging / prod | Drives environment-aware policy rules |
| ManagedBy | Terraform | Signals infrastructure-as-code ownership |
| Compliance | SOC2-PCI-HIPAA | Compliance scope for auditors |
| Project | everley-3tier | Cost attribution and resource grouping |

Tags are applied via AWS provider `default_tags` — every resource inherits them automatically without being written per-resource.

---

## 7. CI/CD Pipeline — Every Commit is Gated

### Trigger Conditions

Pipeline runs automatically on push or pull request to `main` when files change in `terraform/`, `policies/`, or `.github/workflows/infrastructure-pipeline.yml`.

### Pipeline Stages

```
git push / pull_request
        |
        v
[JOB 1] security-scan
        Checkov scans terraform/ + custom Everley policies
        Uploads SARIF to GitHub Security tab
        FAIL -> pipeline stops
        |
        v (pass)
[JOB 2] tf-validate
        terraform fmt -check (formatting)
        terraform init -backend=false
        terraform validate
        Posts result table to PR as comment
        FAIL -> pipeline stops
        |
        v (pass)
[JOB 3] tf-plan + OPA
        AWS auth via OIDC -> Terraform-Dev-Role
        terraform plan -out=tfplan -var="db_password=***"
        terraform show -json tfplan > tfplan.json
        opa eval all 10 EVERLEY policies
        Posts plan output + OPA result to PR as comment
        Uploads tfplan artifact (5-day retention)
        FAIL -> pipeline stops
        |
        v (pass, main branch only)
[JOB 4] tf-apply              <- MANUAL APPROVAL REQUIRED
        Downloads tfplan artifact
        terraform apply (approved plan only)
        |
        v (deployed)
[JOB 5] connectivity-check
        Runs scripts/test_connectivity.sh
        Verifies VPC, subnets, IGW, NAT GW, RDS, SGs all healthy
        Publishes results as GitHub Actions job summary
```

### Key Pipeline Security Properties

| Property | Implementation |
|---|---|
| No AWS keys in GitHub secrets | OIDC only — role-to-assume: arn:aws:iam::803103365620:role/Terraform-Dev-Role |
| DB password never in logs | ${{ secrets.DB_PASSWORD }} is automatically masked in all output |
| Plans are auditable | tfplan.json uploaded as artifact — full record of every intended change |
| PRs get plan output automatically | GitHub script posts plan + OPA result as PR comment |
| Security findings in Security tab | Checkov SARIF results visible without accessing pipeline logs |

---

## 8. Compliance Coverage

| Control | SOC 2 | PCI DSS | HIPAA | Enforcement |
|---|---|---|---|---|
| Encryption at rest | CC6.1 | Req 3.5 | 164.312(a)(2)(iv) | EVERLEY-001, EVERLEY-009, CKV_EVERLEY_1 |
| Customer-managed keys | CC6.1 | Req 3.6 | 164.312(a)(2)(iv) | EVERLEY-009, CKV_EVERLEY_1 |
| Key rotation | CC6.1 | Req 3.6 | 164.312 | EVERLEY-008 |
| Encryption in transit | CC6.7 | Req 4.1 | 164.312(e)(2)(ii) | require_secure_transport = ON |
| No public database | CC6.6 | Req 1.3 | 164.312(e)(1) | EVERLEY-002 |
| Network segmentation | CC6.6 | Req 1 | 164.312(e)(1) | 3-tier SG architecture, EVERLEY-006 |
| No unrestricted access | CC6.6 | Req 1.2 | 164.312 | EVERLEY-006, EVERLEY-010 |
| Audit logging — network | CC7.2 | Req 10 | 164.312(b) | VPC Flow Logs, EVERLEY-007 |
| Backup and retention | A1.2 | Req 12.10 | 164.308(a)(7) | EVERLEY-003, 7-day minimum |
| High availability | A1.2 | Req 12 | 164.308(a)(7) | EVERLEY-004 (Multi-AZ required in prod) |
| Change management | CC8.1 | Req 6.4 | 164.308 | Git history + pipeline gating on every commit |
| Asset inventory / tagging | CC6.3 | — | — | EVERLEY-005, CKV_EVERLEY_2 |
| Deletion protection | A1.2 | — | 164.308(a)(7) | CKV_EVERLEY_3 (prod only) |
| Least privilege | CC6.3 | Req 7 | 164.312(a)(1) | OIDC role, SG group-to-group rules |
| No default credentials | CC6.1 | Req 2.1 | — | Secrets Manager, no hardcoded passwords |

All resources carry `Compliance = "SOC2-PCI-HIPAA"` tag — enabling compliance-scoped queries in AWS Config and Security Hub.

---

## 9. Secrets & Credentials Management

| Secret | Where stored | How accessed |
|---|---|---|
| DB password | AWS Secrets Manager `everley/dev/db-password` | Injected as GitHub Actions secret DB_PASSWORD at runtime only |
| AWS credentials | Not stored — OIDC only | STS issues short-lived token per pipeline run |
| Terraform state | S3 (KMS-encrypted, public access blocked) | Terraform-Dev-Role only |

**What does NOT exist anywhere:**
- AWS access keys in code, `.env` files, or pipeline YAML
- Database password in any `.tf` or `.tfvars` file
- Hardcoded secrets anywhere in Git history

---

## 10. Monitoring & Operational Visibility

### CloudWatch Alarms

| Alarm | Condition | Purpose |
|---|---|---|
| `rds-cpu-high` | CPU > 80% for 2x 5-minute periods | Performance alert |
| `rds-storage-low` | Free storage < 5 GB | Capacity alert |

### VPC Flow Logs

All network traffic logged to CloudWatch `/aws/vpc/everley-3tier-dev/flow-logs`, 30-day retention. Used for security incident investigation and SOC 2 / PCI audit evidence.

### RDS Enhanced Monitoring

60-second granularity: CPU, memory, disk I/O, network throughput, DB connections.

### RDS Performance Insights

Query-level performance, KMS-encrypted, 7-day retention. Identifies slow queries and lock contention without direct database access.

### RDS Slow Query Log

Queries over 2 seconds logged (`slow_query_log = 1`, `long_query_time = 2`).

---

## 11. Environment Configuration

### Development Values (`terraform/environments/dev/terraform.tfvars`)

| Parameter | Value |
|---|---|
| aws_region | us-east-1 |
| environment | dev |
| project_name | everley-3tier |
| cost_center | EV-INFRA-001 |
| vpc_cidr | 10.0.0.0/16 |
| availability_zones | us-east-1a, us-east-1b |
| web_subnet_cidrs | 10.0.1.0/24, 10.0.2.0/24 |
| app_subnet_cidrs | 10.0.10.0/24, 10.0.11.0/24 |
| db_subnet_cidrs | 10.0.20.0/24, 10.0.21.0/24 |
| flow_log_retention_days | 30 |
| db_instance_class | db.t3.micro |
| db_allocated_storage | 20 GB (max 50 GB auto-scaling) |
| db_backup_retention_days | 7 |
| db_multi_az | false (dev only) |
| db_deletion_protection | false (dev only) |

### Terraform State Backend

| Setting | Value |
|---|---|
| S3 bucket | everley-terraform-state-803103365620 |
| State key | dev/terraform.tfstate |
| Encryption | KMS (encrypt = true) |
| Lock table | everley-terraform-locks (DynamoDB) |

---

## 12. Project File Structure

```
aws-everley-demo/
|
+-- .github/
|   +-- workflows/
|       +-- infrastructure-pipeline.yml    <- Full CI/CD pipeline (5 stages)
|
+-- terraform/
|   +-- environments/
|   |   +-- dev/
|   |       +-- main.tf                    <- Wires all 3 modules, S3 backend, provider
|   |       +-- variables.tf               <- All input variable declarations
|   |       +-- outputs.tf                 <- VPC ID, RDS endpoint, subnet IDs
|   |       +-- terraform.tfvars           <- Dev environment values
|   |
|   +-- modules/
|       +-- vpc/
|       |   +-- main.tf                    <- VPC, IGW, NAT GW, subnets, routes, flow logs
|       |   +-- variables.tf
|       |   +-- outputs.tf
|       |
|       +-- security_groups/
|       |   +-- main.tf                    <- Web, App, DB, Bastion security groups
|       |   +-- variables.tf
|       |   +-- outputs.tf
|       |
|       +-- rds/
|           +-- main.tf                    <- KMS key, parameter group, RDS, IAM, CW alarms
|           +-- variables.tf
|           +-- outputs.tf
|
+-- policies/
|   +-- checkov/
|   |   +-- .checkov.yaml                  <- Checkov scan configuration
|   |   +-- custom_policies/
|   |       +-- CKV_EVERLEY_1.py           <- CMK encryption check
|   |       +-- CKV_EVERLEY_2.py           <- Required tags check
|   |       +-- CKV_EVERLEY_3.py           <- Prod deletion protection check
|   |
|   +-- opa/
|       +-- everley_insurance.rego         <- All 10 EVERLEY OPA policies
|
+-- scripts/
|   +-- bootstrap.ps1                      <- Creates S3 + DynamoDB state backend
|   +-- test_connectivity.sh               <- Post-deploy connectivity verification
|
+-- CLIENT_DEMO.md                         <- This document
```

---

## 13. Deployment Summary — What Was Built

The following AWS resources are live in account 803103365620:

| Resource | Name | Status |
|---|---|---|
| S3 state bucket | everley-terraform-state-803103365620 | Active, versioned, KMS-encrypted |
| DynamoDB lock table | everley-terraform-locks | Active, PAY_PER_REQUEST |
| Secrets Manager secret | everley/dev/db-password | Active, 32-char password |
| IAM Role | Terraform-Dev-Role | Active, OIDC trust configured |
| GitHub OIDC Provider | token.actions.githubusercontent.com | Active |
| GitHub Actions secret | DB_PASSWORD | Set and encrypted |
| GitHub repository | ashok4224/aws-everley-demo | Code pushed, pipeline ready |

The full VPC + Security Groups + RDS infrastructure provisions automatically on the next push to `main` once the manual approval gate is clicked in GitHub Actions.

---

## 14. Roadmap — Staging & Production

The modular structure means adding environments requires only new `terraform/environments/staging/` and `terraform/environments/prod/` folders. All 3 modules and all 13 policies are reused unchanged.

| Parameter | Dev | Staging | Production |
|---|---|---|---|
| db_instance_class | db.t3.micro | db.t3.medium | db.r6g.large or higher |
| db_multi_az | false | true | **true** (EVERLEY-004 enforced) |
| db_deletion_protection | false | true | **true** (CKV_EVERLEY_3 enforced) |
| db_backup_retention_days | 7 | 14 | 30 |
| flow_log_retention_days | 30 | 90 | 365 |
| State key | dev/terraform.tfstate | staging/terraform.tfstate | prod/terraform.tfstate |

All 13 Everley policies apply to every environment. Production-specific rules (EVERLEY-004, CKV_EVERLEY_3) automatically enforce stricter requirements based on the `Environment` tag value — no code changes needed.

---

*End of Document*
*Everley Insurance — AWS Infrastructure Project | Version 1.0 | April 30, 2026*
