##############################################################################
# environments/dev/main.tf
# Everley Insurance - Development Environment
##############################################################################

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  backend "s3" {
    bucket         = "everley-terraform-state-803103365620"
    key            = "dev/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "everley-terraform-locks"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Company     = "Everley Insurance"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Compliance  = "SOC2-PCI-HIPAA"
      Project     = var.project_name
      CostCenter  = var.cost_center
    }
  }
}

# ---------------------------------------------------------------------------
# VPC Module
# ---------------------------------------------------------------------------
module "vpc" {
  source = "../../modules/vpc"

  project_name            = var.project_name
  environment             = var.environment
  vpc_cidr                = var.vpc_cidr
  availability_zones      = var.availability_zones
  web_subnet_cidrs        = var.web_subnet_cidrs
  app_subnet_cidrs        = var.app_subnet_cidrs
  db_subnet_cidrs         = var.db_subnet_cidrs
  flow_log_retention_days = var.flow_log_retention_days
}

# ---------------------------------------------------------------------------
# Security Groups Module
# ---------------------------------------------------------------------------
module "security_groups" {
  source = "../../modules/security_groups"

  project_name = var.project_name
  environment  = var.environment
  vpc_id       = module.vpc.vpc_id
}

# ---------------------------------------------------------------------------
# RDS Module
# ---------------------------------------------------------------------------
module "rds" {
  source = "../../modules/rds"

  project_name             = var.project_name
  environment              = var.environment
  db_subnet_ids            = module.vpc.db_subnet_ids
  sg_db_id                 = module.security_groups.sg_db_id
  db_engine                = var.db_engine
  db_engine_version        = var.db_engine_version
  db_instance_class        = var.db_instance_class
  db_allocated_storage     = var.db_allocated_storage
  db_max_allocated_storage = var.db_max_allocated_storage
  db_name                  = var.db_name
  db_username              = var.db_username
  db_password              = var.db_password
  db_backup_retention_days = var.db_backup_retention_days
  db_multi_az              = var.db_multi_az
  db_deletion_protection   = var.db_deletion_protection
}

# ---------------------------------------------------------------------------
# EC2 Module — Web Server (React.js) + App Server (Spring Boot)
# ---------------------------------------------------------------------------
module "ec2" {
  source = "../../modules/ec2"

  project_name = var.project_name
  environment  = var.environment

  # Place each instance in the first AZ subnet (single instance per tier — demo)
  web_subnet_id = module.vpc.web_subnet_ids[0]
  app_subnet_id = module.vpc.app_subnet_ids[0]

  sg_web_id = module.security_groups.sg_web_id
  sg_app_id = module.security_groups.sg_app_id

  web_instance_type = "t3.micro"
  app_instance_type = "t3.small"
}

# ---------------------------------------------------------------------------
# EKS Module — Kubernetes cluster + ALB for containerised workloads
# ---------------------------------------------------------------------------
module "eks" {
  source = "../../modules/eks"

  project_name = var.project_name
  environment  = var.environment
  vpc_id       = module.vpc.vpc_id

  web_subnet_ids = module.vpc.web_subnet_ids
  app_subnet_ids = module.vpc.app_subnet_ids

  k8s_version        = "1.31"
  node_instance_type = "t3.medium"
}
