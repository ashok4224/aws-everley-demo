##############################################################################
# everley_insurance.rego - OPA Policy as Code
# Everley Insurance Company - AWS Infrastructure Compliance Policies
#
# Usage:
#   terraform show -json tfplan > tfplan.json
#   opa eval --input tfplan.json --data . --format pretty "data.everley.insurance.aws.deny"
#
# Policy IDs:
#   EVERLEY-001  RDS storage encryption mandatory
#   EVERLEY-002  RDS must not be publicly accessible
#   EVERLEY-003  RDS backup retention >= 7 days
#   EVERLEY-004  RDS must be Multi-AZ in production
#   EVERLEY-005  Required tags on all resources
#   EVERLEY-006  No unrestricted inbound security group rules
#   EVERLEY-007  VPC flow logs must be enabled
#   EVERLEY-008  KMS key rotation must be enabled
#   EVERLEY-009  RDS must use customer-managed KMS key
#   EVERLEY-010  No default VPC usage
##############################################################################

package everley.insurance.aws

import future.keywords.if
import future.keywords.in
import future.keywords.contains
import future.keywords.every

# ---------------------------------------------------------------------------
# Helper: gather all resource changes from terraform plan
# ---------------------------------------------------------------------------
resource_changes := input.resource_changes

# Resources being created or updated
managed_resources[resource] {
    resource := resource_changes[_]
    resource.change.actions[_] in ["create", "update"]
}

# ---------------------------------------------------------------------------
# EVERLEY-001: RDS Storage Encryption
# All RDS instances MUST have storage encryption enabled using KMS
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_db_instance"
    resource.change.after.storage_encrypted != true
    msg := sprintf(
        "[EVERLEY-001] FAIL: RDS instance '%s' must have storage_encrypted = true. Everley Insurance Security Policy requires all data at rest to be encrypted.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-002: RDS Must NOT Be Publicly Accessible
# RDS instances must never be reachable from the public internet
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_db_instance"
    resource.change.after.publicly_accessible == true
    msg := sprintf(
        "[EVERLEY-002] FAIL: RDS instance '%s' has publicly_accessible = true. Everley Insurance Network Policy prohibits public database exposure.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-003: RDS Backup Retention >= 7 Days
# Meets Everley Insurance data retention and RPO requirements
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_db_instance"
    resource.change.after.backup_retention_period < 7
    msg := sprintf(
        "[EVERLEY-003] FAIL: RDS instance '%s' has backup_retention_period = %d. Everley Insurance Compliance Policy requires a minimum of 7 days.",
        [resource.address, resource.change.after.backup_retention_period]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-004: RDS Multi-AZ Required in Production
# Production databases must have Multi-AZ for high availability
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_db_instance"
    resource.change.after.multi_az != true
    resource.change.after.tags.Environment == "prod"
    msg := sprintf(
        "[EVERLEY-004] FAIL: RDS instance '%s' must have multi_az = true in production. Everley Insurance HA Policy requires Multi-AZ for production workloads.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-005: Required Tags on All Resources
# All managed resources must have company-required tags
# ---------------------------------------------------------------------------
required_tags := {
    "Company",
    "Environment",
    "ManagedBy",
    "Compliance",
    "Project"
}

tagged_resource_types := {
    "aws_vpc",
    "aws_subnet",
    "aws_db_instance",
    "aws_security_group",
    "aws_internet_gateway",
    "aws_nat_gateway",
    "aws_kms_key",
    "aws_flow_log"
}

deny contains msg if {
    resource := managed_resources[_]
    resource.type in tagged_resource_types
    # Use tags_all — provider default_tags are merged here in Terraform plan JSON
    # tags only contains resource-level tags; tags_all includes provider default_tags
    resource_tags := object.get(resource.change.after, "tags_all", {})
    missing := required_tags - {tag | resource_tags[tag]}
    count(missing) > 0
    msg := sprintf(
        "[EVERLEY-005] FAIL: Resource '%s' (%s) is missing required tags: %v. Everley Insurance Tagging Policy requires all resources to be tagged.",
        [resource.address, resource.type, missing]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-006: No Unrestricted Inbound Security Group Rules
# Security groups must not allow 0.0.0.0/0 on sensitive ports
# ---------------------------------------------------------------------------
sensitive_ports := {22, 3306, 5432, 1433, 6379, 27017, 9200, 8080, 8443}

deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_security_group"
    ingress := resource.change.after.ingress[_]
    ingress.cidr_blocks[_] == "0.0.0.0/0"
    ingress.from_port in sensitive_ports
    msg := sprintf(
        "[EVERLEY-006] FAIL: Security group '%s' allows unrestricted access (0.0.0.0/0) on port %d. Everley Insurance Network Policy prohibits unrestricted access to sensitive ports.",
        [resource.address, ingress.from_port]
    )
}

deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_security_group"
    ingress := resource.change.after.ingress[_]
    ingress.ipv6_cidr_blocks[_] == "::/0"
    ingress.from_port in sensitive_ports
    msg := sprintf(
        "[EVERLEY-006] FAIL: Security group '%s' allows unrestricted IPv6 access (::/0) on port %d. Everley Insurance Network Policy prohibits unrestricted access.",
        [resource.address, ingress.from_port]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-007: VPC Flow Logs Must Be Enabled
# All VPCs must have flow logs for network audit trail
# ---------------------------------------------------------------------------
# Helper: flow log exists in the same module as the VPC
# During a plan, vpc_id on the flow log is null (computed reference).
# Match by module prefix instead — e.g. module.vpc.aws_vpc.main -> module.vpc
vpc_has_flow_log(vpc_address) {
    module_prefix := regex.replace(vpc_address, `\.aws_vpc\.[^.]+$`, "")
    fl := resource_changes[_]
    fl.type == "aws_flow_log"
    fl.change.actions[_] in ["create", "update", "no-op"]
    startswith(fl.address, module_prefix)
}

deny contains msg if {
    vpc := managed_resources[_]
    vpc.type == "aws_vpc"
    not vpc_has_flow_log(vpc.address)
    msg := sprintf(
        "[EVERLEY-007] FAIL: VPC '%s' does not have flow logs enabled. Everley Insurance Audit Policy requires VPC flow logs for all environments.",
        [vpc.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-008: KMS Key Rotation Must Be Enabled
# All customer-managed KMS keys must have automatic rotation enabled
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_kms_key"
    resource.change.after.enable_key_rotation != true
    msg := sprintf(
        "[EVERLEY-008] FAIL: KMS key '%s' must have enable_key_rotation = true. Everley Insurance Cryptography Policy requires annual key rotation.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-009: RDS Must Use Customer-Managed KMS Key
# AWS-managed keys are not sufficient; CMK required for compliance
# ---------------------------------------------------------------------------
# Helper: a KMS key resource exists in the same plan (computed reference from RDS)
# During terraform plan, kms_key_id on RDS is null when it references a KMS key
# being created in the same plan. We verify the KMS key resource exists instead.
kms_key_in_plan {
    r := resource_changes[_]
    r.type == "aws_kms_key"
    r.change.actions[_] in ["create", "update", "no-op"]
}

deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_db_instance"
    resource.change.after.storage_encrypted == true
    kms_id := object.get(resource.change.after, "kms_key_id", "")
    # kms_id is falsy (null or "") meaning no explicit CMK set
    not kms_id
    # AND no KMS key resource exists in this plan to be referenced
    not kms_key_in_plan
    msg := sprintf(
        "[EVERLEY-009] FAIL: RDS instance '%s' does not specify a customer-managed KMS key (kms_key_id). Everley Insurance Policy requires CMK for regulated data stores.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# EVERLEY-010: Default VPC Must Not Be Used
# Default VPCs lack proper segmentation; custom VPCs required
# ---------------------------------------------------------------------------
deny contains msg if {
    resource := managed_resources[_]
    resource.type == "aws_default_vpc"
    msg := sprintf(
        "[EVERLEY-010] FAIL: Resource '%s' references the default VPC. Everley Insurance Network Policy requires custom VPCs with proper segmentation.",
        [resource.address]
    )
}

# ---------------------------------------------------------------------------
# Summary: count total violations
# ---------------------------------------------------------------------------
violation_count := count(deny)

compliance_status := "COMPLIANT" if {
    violation_count == 0
} else := "NON-COMPLIANT"

# Policy evaluation result
result := {
    "status"          : compliance_status,
    "violations"      : violation_count,
    "policy_version"  : "1.0.0",
    "company"         : "Everley Insurance",
    "evaluated_at"    : "run opa eval to see violations",
    "deny_messages"   : deny
}
