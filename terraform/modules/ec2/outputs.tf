##############################################################################
# modules/ec2/outputs.tf
# Everley Insurance - EC2 Module Outputs
##############################################################################

output "web_instance_id" {
  description = "Web server EC2 instance ID"
  value       = aws_instance.web.id
}

output "web_public_ip" {
  description = "Web server Elastic IP (stable public endpoint for React app)"
  value       = aws_eip.web.public_ip
}

output "app_instance_id" {
  description = "App server EC2 instance ID"
  value       = aws_instance.app.id
}

output "app_private_ip" {
  description = "App server private IP (reachable from web tier on port 8080)"
  value       = aws_instance.app.private_ip
}
