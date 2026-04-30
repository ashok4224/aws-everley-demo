##############################################################################
# modules/rds/variables.tf
# Everley Insurance - RDS Module Inputs
##############################################################################

variable "project_name" {
  description = "Project / application name used as resource prefix"
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev | staging | prod)"
  type        = string
}

variable "db_subnet_ids" {
  description = "List of DB-tier private subnet IDs for the RDS subnet group"
  type        = list(string)
}

variable "sg_db_id" {
  description = "Security Group ID for DB tier"
  type        = string
}

variable "db_engine" {
  description = "RDS database engine"
  type        = string
  default     = "mysql"
}

variable "db_engine_version" {
  description = "RDS engine version"
  type        = string
  default     = "8.0"
}

variable "db_instance_class" {
  description = "RDS instance type"
  type        = string
  default     = "db.t3.micro"
}

variable "db_allocated_storage" {
  description = "RDS initial storage allocation in GiB"
  type        = number
  default     = 20
}

variable "db_max_allocated_storage" {
  description = "RDS max autoscaling storage in GiB"
  type        = number
  default     = 100
}

variable "db_name" {
  description = "Initial database name"
  type        = string
  default     = "everleydb"
}

variable "db_username" {
  description = "RDS master username"
  type        = string
  sensitive   = true
}

variable "db_password" {
  description = "RDS master password (stored in Secrets Manager in prod)"
  type        = string
  sensitive   = true
  default     = ""
}

variable "db_backup_retention_days" {
  description = "RDS automated backup retention in days (Everley Policy: min 7)"
  type        = number
  default     = 7

  validation {
    condition     = var.db_backup_retention_days >= 7
    error_message = "Everley Insurance Policy EVERLEY-003: DB backup retention must be >= 7 days."
  }
}

variable "db_multi_az" {
  description = "Enable Multi-AZ deployment for RDS"
  type        = bool
  default     = false
}

variable "db_deletion_protection" {
  description = "Enable deletion protection on RDS"
  type        = bool
  default     = false
}
