##############################################################################
# modules/rds/outputs.tf
# Everley Insurance - RDS Module Outputs
##############################################################################

output "rds_endpoint" {
  description = "RDS instance endpoint (hostname:port)"
  value       = aws_db_instance.main.endpoint
}

output "rds_arn" {
  description = "RDS instance ARN"
  value       = aws_db_instance.main.arn
}

output "rds_identifier" {
  description = "RDS instance identifier"
  value       = aws_db_instance.main.identifier
}

output "rds_db_name" {
  description = "Initial database name"
  value       = aws_db_instance.main.db_name
}

output "rds_kms_key_arn" {
  description = "KMS key ARN used for RDS encryption"
  value       = aws_kms_key.rds.arn
}
