##############################################################################
# modules/rds/main.tf - RDS MySQL with encryption, monitoring, alarms
# Everley Insurance - RDS Module
#
#  Policies enforced:
#   EVERLEY-001: Storage encryption mandatory
#   EVERLEY-002: Not publicly accessible
#   EVERLEY-003: Backup retention >= 7 days
#   EVERLEY-004: Multi-AZ in prod
##############################################################################

# ---------------------------------------------------------------------------
# KMS Key for RDS Encryption (EVERLEY-001)
# ---------------------------------------------------------------------------
resource "aws_kms_key" "rds" {
  description             = "KMS key for RDS encryption - Everley Insurance ${var.environment}"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  tags = {
    Name = "${var.project_name}-${var.environment}-rds-kms"
    Tier = "db"
  }
}

resource "aws_kms_alias" "rds" {
  name          = "alias/${var.project_name}-${var.environment}-rds"
  target_key_id = aws_kms_key.rds.key_id
}

# ---------------------------------------------------------------------------
# Random password (used if db_password variable is empty)
# ---------------------------------------------------------------------------
resource "random_password" "db" {
  length           = 32
  special          = true
  override_special = "!#$%^&*()-_=+[]{}|;:,.<>?"
}

locals {
  db_password_final = var.db_password != "" ? var.db_password : random_password.db.result
}

# ---------------------------------------------------------------------------
# RDS Subnet Group — Uses DB-tier private subnets passed in
# ---------------------------------------------------------------------------
resource "aws_db_subnet_group" "main" {
  name        = "${var.project_name}-${var.environment}-db-subnet-group"
  description = "DB subnet group for Everley Insurance 3-tier - ${var.environment}"
  subnet_ids  = var.db_subnet_ids

  tags = {
    Name = "${var.project_name}-${var.environment}-db-subnet-group"
    Tier = "db"
  }
}

# ---------------------------------------------------------------------------
# RDS Parameter Group — MySQL 8.0 hardened settings
# ---------------------------------------------------------------------------
resource "aws_db_parameter_group" "main" {
  name        = "${var.project_name}-${var.environment}-db-params"
  family      = "mysql8.0"
  description = "Everley Insurance hardened MySQL 8.0 parameters"

  parameter {
    name  = "require_secure_transport"
    value = "ON"
  }

  parameter {
    name  = "local_infile"
    value = "0"
  }

  parameter {
    name  = "general_log"
    value = "0"
  }

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-db-params"
    Tier = "db"
  }
}

# ---------------------------------------------------------------------------
# RDS Option Group
# ---------------------------------------------------------------------------
resource "aws_db_option_group" "main" {
  name                     = "${var.project_name}-${var.environment}-db-options"
  option_group_description = "Everley Insurance MySQL 8.0 options"
  engine_name              = var.db_engine
  major_engine_version     = "8.0"

  tags = {
    Name = "${var.project_name}-${var.environment}-db-options"
    Tier = "db"
  }
}

# ---------------------------------------------------------------------------
# RDS Instance — MySQL 8.0
# ---------------------------------------------------------------------------
resource "aws_db_instance" "main" {
  identifier = "${var.project_name}-${var.environment}-rds"

  engine         = var.db_engine
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class

  allocated_storage     = var.db_allocated_storage
  max_allocated_storage = var.db_max_allocated_storage
  storage_type          = "gp3"

  # Encryption — EVERLEY-001
  storage_encrypted = true
  kms_key_id        = aws_kms_key.rds.arn

  db_name  = var.db_name
  username = var.db_username
  password = local.db_password_final

  # Network — EVERLEY-002
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.sg_db_id]
  publicly_accessible    = false

  # HA — EVERLEY-004
  multi_az = var.db_multi_az

  # Backup — EVERLEY-003
  backup_retention_period = var.db_backup_retention_days
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:04:00-Mon:05:00"

  parameter_group_name = aws_db_parameter_group.main.name
  option_group_name    = aws_db_option_group.main.name

  deletion_protection       = var.db_deletion_protection
  skip_final_snapshot       = var.environment != "prod"
  final_snapshot_identifier = "${var.project_name}-${var.environment}-final-snapshot"
  copy_tags_to_snapshot     = true

  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.rds_enhanced_monitoring.arn

  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.rds.arn
  performance_insights_retention_period = 7

  auto_minor_version_upgrade = true

  # CKV_AWS_129: Enable CloudWatch log exports for audit and error visibility
  enabled_cloudwatch_logs_exports = ["audit", "error", "slowquery"]

  tags = {
    Name = "${var.project_name}-${var.environment}-rds"
    Tier = "db"
  }

  depends_on = [
    aws_db_subnet_group.main,
    aws_db_parameter_group.main,
  ]
}

# ---------------------------------------------------------------------------
# IAM Role for RDS Enhanced Monitoring
# ---------------------------------------------------------------------------
resource "aws_iam_role" "rds_enhanced_monitoring" {
  name = "${var.project_name}-${var.environment}-rds-monitoring-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "monitoring.rds.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-rds-monitoring-role"
    Tier = "db"
  }
}

resource "aws_iam_role_policy_attachment" "rds_enhanced_monitoring" {
  role       = aws_iam_role.rds_enhanced_monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# ---------------------------------------------------------------------------
# CloudWatch Alarms for RDS
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${var.project_name}-${var.environment}-rds-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Everley Insurance: RDS CPU utilization is high"

  dimensions = {
    DBInstanceIdentifier = aws_db_instance.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-rds-cpu-alarm"
    Tier = "db"
  }
}

resource "aws_cloudwatch_metric_alarm" "rds_storage" {
  alarm_name          = "${var.project_name}-${var.environment}-rds-storage-low"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "FreeStorageSpace"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 5368709120   # 5 GiB
  alarm_description   = "Everley Insurance: RDS free storage space is low"

  dimensions = {
    DBInstanceIdentifier = aws_db_instance.main.id
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-rds-storage-alarm"
    Tier = "db"
  }
}
