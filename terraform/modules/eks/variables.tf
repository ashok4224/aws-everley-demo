##############################################################################
# modules/eks/variables.tf
# Everley Insurance - EKS Module Variables
##############################################################################

variable "project_name" {
  description = "Project name prefix for all resources"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev / prod)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID to deploy the EKS cluster into"
  type        = string
}

variable "web_subnet_ids" {
  description = "Public web-tier subnet IDs — used for the public ALB (requires 2 AZs)"
  type        = list(string)
}

variable "app_subnet_ids" {
  description = "Private app-tier subnet IDs — EKS nodes run here"
  type        = list(string)
}

variable "k8s_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.31"
}

variable "node_instance_type" {
  description = "EC2 instance type for EKS worker nodes (t3.medium minimum for K8s system pods)"
  type        = string
  default     = "t3.medium"
}
