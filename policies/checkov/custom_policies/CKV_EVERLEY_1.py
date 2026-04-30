"""
CKV_EVERLEY_1 - Everley Insurance Custom Checkov Policy
Ensure RDS storage encryption uses a customer-managed KMS key (not AWS default)

Everley Insurance Policy: EVERLEY-001 / EVERLEY-009
Severity: HIGH
"""

from checkov.common.models.enums import CheckResult, CheckCategories
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck


class EvleyRDSCustomKMSEncryption(BaseResourceCheck):
    def __init__(self):
        name = (
            "Ensure RDS instance uses customer-managed KMS key for encryption "
            "(Everley Insurance Policy EVERLEY-001/009)"
        )
        id = "CKV_EVERLEY_1"
        supported_resources = ["aws_db_instance"]
        categories = [CheckCategories.ENCRYPTION]
        super().__init__(
            name=name,
            id=id,
            categories=categories,
            supported_resources=supported_resources,
        )

    def scan_resource_conf(self, conf):
        # storage_encrypted must be True
        encrypted = conf.get("storage_encrypted", [False])
        if isinstance(encrypted, list):
            encrypted = encrypted[0]

        if not encrypted:
            return CheckResult.FAILED

        # kms_key_id must be set (not empty) — CMK required
        kms_key_id = conf.get("kms_key_id", [""])
        if isinstance(kms_key_id, list):
            kms_key_id = kms_key_id[0]

        if not kms_key_id or kms_key_id == "":
            return CheckResult.FAILED

        return CheckResult.PASSED


check = EvleyRDSCustomKMSEncryption()
