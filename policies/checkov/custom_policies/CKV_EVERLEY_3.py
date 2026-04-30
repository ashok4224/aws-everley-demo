"""
CKV_EVERLEY_3 - Everley Insurance Custom Checkov Policy
Ensure RDS has deletion protection enabled in production environments

Everley Insurance Policy: Data Protection / EVERLEY-003 extension
Severity: HIGH
"""

from checkov.common.models.enums import CheckResult, CheckCategories
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck


class EvleyRDSDeletionProtection(BaseResourceCheck):
    def __init__(self):
        name = (
            "Ensure RDS deletion protection is enabled for production "
            "(Everley Insurance Data Protection Policy)"
        )
        id = "CKV_EVERLEY_3"
        supported_resources = ["aws_db_instance"]
        categories = [CheckCategories.BACKUP_AND_RECOVERY]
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

        environment = tags.get("Environment", "").lower() if isinstance(tags, dict) else ""

        # Only enforce deletion protection check for production
        if environment not in ("prod", "production"):
            return CheckResult.PASSED

        deletion_protection = conf.get("deletion_protection", [False])
        if isinstance(deletion_protection, list):
            deletion_protection = deletion_protection[0]

        if deletion_protection:
            return CheckResult.PASSED

        self.details.append(
            "Production RDS instance must have deletion_protection = true "
            "(Everley Insurance: prevents accidental data loss)"
        )
        return CheckResult.FAILED


check = EvleyRDSDeletionProtection()
