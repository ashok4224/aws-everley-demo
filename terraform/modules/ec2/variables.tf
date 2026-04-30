##############################################################################
# modules/ec2/variables.tf
# Everley Insurance - EC2 Module Variables
##############################################################################

variable "project_name" {
  description = "Project name prefix for all resources"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev / prod)"
  type        = string
}

# ---------------------------------------------------------------------------
# Networking
# ---------------------------------------------------------------------------
variable "web_subnet_id" {
  description = "Public web-tier subnet ID for the web server"
  type        = string
}

variable "app_subnet_id" {
  description = "Private app-tier subnet ID for the app server"
  type        = string
}

variable "sg_web_id" {
  description = "Security Group ID for the web tier"
  type        = string
}

variable "sg_app_id" {
  description = "Security Group ID for the app tier"
  type        = string
}

# ---------------------------------------------------------------------------
# Instance sizing
# ---------------------------------------------------------------------------
variable "web_instance_type" {
  description = "EC2 instance type for the web server"
  type        = string
  default     = "t3.micro"
}

variable "app_instance_type" {
  description = "EC2 instance type for the app server (JVM needs more RAM)"
  type        = string
  default     = "t3.small"
}
