##############################################################################
# modules/vpc/outputs.tf
# Everley Insurance - VPC Module Outputs
##############################################################################

output "vpc_id" {
  description = "ID of the main VPC"
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "CIDR block of the main VPC"
  value       = aws_vpc.main.cidr_block
}

output "igw_id" {
  description = "ID of the Internet Gateway"
  value       = aws_internet_gateway.main.id
}

output "nat_gateway_ids" {
  description = "IDs of the NAT Gateways (one per AZ)"
  value       = aws_nat_gateway.main[*].id
}

output "nat_gateway_public_ips" {
  description = "Elastic IPs of NAT Gateways"
  value       = aws_eip.nat[*].public_ip
}

output "web_subnet_ids" {
  description = "IDs of public Web-tier subnets"
  value       = aws_subnet.web[*].id
}

output "web_subnet_cidrs" {
  description = "CIDR blocks of Web-tier subnets"
  value       = aws_subnet.web[*].cidr_block
}

output "app_subnet_ids" {
  description = "IDs of private App-tier subnets"
  value       = aws_subnet.app[*].id
}

output "app_subnet_cidrs" {
  description = "CIDR blocks of App-tier subnets"
  value       = aws_subnet.app[*].cidr_block
}

output "db_subnet_ids" {
  description = "IDs of private DB-tier subnets"
  value       = aws_subnet.db[*].id
}

output "db_subnet_cidrs" {
  description = "CIDR blocks of DB-tier subnets"
  value       = aws_subnet.db[*].cidr_block
}
