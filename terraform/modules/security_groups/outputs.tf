##############################################################################
# modules/security_groups/outputs.tf
# Everley Insurance - Security Groups Module Outputs
##############################################################################

output "sg_web_id" {
  description = "Security Group ID for Web tier"
  value       = aws_security_group.web.id
}

output "sg_app_id" {
  description = "Security Group ID for App tier"
  value       = aws_security_group.app.id
}

output "sg_db_id" {
  description = "Security Group ID for DB tier"
  value       = aws_security_group.db.id
}

output "sg_bastion_id" {
  description = "Security Group ID for Bastion host"
  value       = aws_security_group.bastion.id
}
