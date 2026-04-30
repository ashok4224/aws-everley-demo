"""
CKV_EVERLEY_2 - Everley Insurance Custom Checkov Policy
Ensure all Everley-required tags are present on tracked resources

Everley Insurance Policy: EVERLEY-005
Severity: MEDIUM
Required tags: Company, Environment, ManagedBy, Compliance, Project
"""

from checkov.common.models.enums import CheckResult, CheckCategories
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck


REQUIRED_TAGS = {"Company", "Environment", "ManagedBy", "Compliance", "Project"}

TRACKED_RESOURCES = [
    "aws_vpc",
    "aws_subnet",
    "aws_db_instance",
    "aws_security_group",
    "aws_internet_gateway",
    "aws_nat_gateway",
    "aws_kms_key",
    "aws_flow_log",
    "aws_instance",
    "aws_lb",
    "aws_eks_cluster",
]


class EvleyRequiredTagsCheck(BaseResourceCheck):
    def __init__(self):
        name = (
            "Ensure all Everley Insurance required tags are present on resources "
            "(Everley Insurance Policy EVERLEY-005)"
        )
        id = "CKV_EVERLEY_2"
        supported_resources = TRACKED_RESOURCES
        categories = [CheckCategories.GENERAL_SECURITY]
        super().__init__(
            name=name,
            id=id,
            categories=categories,
            supported_resources=supported_resources,
        )

    def scan_resource_conf(self, conf):
        tags = conf.get("tags", [{}])
        if isinstance(tags, list):
            tags = tags[0] if tags else {}

        if not isinstance(tags, dict):
            return CheckResult.FAILED

        present_tags = set(tags.keys())
        missing = REQUIRED_TAGS - present_tags

        if missing:
            self.details.append(
                f"Missing required Everley Insurance tags: {sorted(missing)}"
            )
            return CheckResult.FAILED

        return CheckResult.PASSED


check = EvleyRequiredTagsCheck()
