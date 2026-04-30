##############################################################################
# modules/security_groups/variables.tf
# Everley Insurance - Security Groups Module Inputs
##############################################################################

variable "project_name" {
  description = "Project / application name used as resource prefix"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev | staging | prod)"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC to create security groups in"
  type        = string
}
