##############################################################################
# environments/dev/outputs.tf
# Everley Insurance - Development Environment Outputs
##############################################################################

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "web_subnet_ids" {
  description = "Web-tier subnet IDs"
  value       = module.vpc.web_subnet_ids
}

output "app_subnet_ids" {
  description = "App-tier subnet IDs"
  value       = module.vpc.app_subnet_ids
}

output "db_subnet_ids" {
  description = "DB-tier subnet IDs"
  value       = module.vpc.db_subnet_ids
}

output "sg_web_id" {
  description = "Web Security Group ID"
  value       = module.security_groups.sg_web_id
}

output "sg_app_id" {
  description = "App Security Group ID"
  value       = module.security_groups.sg_app_id
}

output "sg_db_id" {
  description = "DB Security Group ID"
  value       = module.security_groups.sg_db_id
}

output "rds_endpoint" {
  description = "RDS endpoint"
  value       = module.rds.rds_endpoint
}

output "rds_identifier" {
  description = "RDS instance identifier"
  value       = module.rds.rds_identifier
}

output "web_public_ip" {
  description = "Web server public IP (Elastic IP) — open http://<ip> to see React placeholder"
  value       = module.ec2.web_public_ip
}

output "web_instance_id" {
  description = "Web server EC2 instance ID"
  value       = module.ec2.web_instance_id
}

output "app_private_ip" {
  description = "App server private IP — reachable from web tier on port 8080"
  value       = module.ec2.app_private_ip
}

output "app_instance_id" {
  description = "App server EC2 instance ID"
  value       = module.ec2.app_instance_id
}
