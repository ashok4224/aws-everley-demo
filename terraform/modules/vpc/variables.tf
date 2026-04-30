##############################################################################
# modules/vpc/variables.tf
# Everley Insurance - VPC Module Inputs
##############################################################################

variable "project_name" {
  description = "Project / application name used as resource prefix"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev | staging | prod)"
  type        = string
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC"
  type        = string
}

variable "availability_zones" {
  description = "List of AZs to deploy subnets into (min 2 for HA)"
  type        = list(string)
}

variable "web_subnet_cidrs" {
  description = "CIDR blocks for public Web-tier subnets (one per AZ)"
  type        = list(string)
}

variable "app_subnet_cidrs" {
  description = "CIDR blocks for private App-tier subnets (one per AZ)"
  type        = list(string)
}

variable "db_subnet_cidrs" {
  description = "CIDR blocks for private DB-tier subnets (one per AZ)"
  type        = list(string)
}

variable "flow_log_retention_days" {
  description = "CloudWatch log retention for VPC flow logs (days)"
  type        = number
  default     = 90
}
