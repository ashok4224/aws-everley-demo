##############################################################################
# environments/dev/terraform.tfvars
# Everley Insurance - Development Environment Values
##############################################################################

aws_region   = "us-east-1"
environment  = "dev"
project_name = "everley-3tier"
cost_center  = "EV-INFRA-001"

# Networking
vpc_cidr                = "10.0.0.0/16"
availability_zones      = ["us-east-1a", "us-east-1b"]
web_subnet_cidrs        = ["10.0.1.0/24", "10.0.2.0/24"]
app_subnet_cidrs        = ["10.0.10.0/24", "10.0.11.0/24"]
db_subnet_cidrs         = ["10.0.20.0/24", "10.0.21.0/24"]
flow_log_retention_days = 30

# RDS — small instances, no HA for dev
db_engine                = "mysql"
db_engine_version        = "8.0"
db_instance_class        = "db.t3.micro"
db_allocated_storage     = 20
db_max_allocated_storage = 50
db_name                  = "everleydb"
db_username              = "everley_admin"
# db_password set via: export TF_VAR_db_password="<secret>"

db_backup_retention_days = 7
db_multi_az              = false
db_deletion_protection   = false
