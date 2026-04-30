##############################################################################
# modules/security_groups/main.tf - Security Groups for Web / App / DB tiers
# Everley Insurance - Security Groups Module
#
#  Traffic Flow:
#   Internet → [Web-SG :80,443] → [App-SG :8080] → [DB-SG :3306]
##############################################################################

# ---------------------------------------------------------------------------
# Web Tier Security Group — Public-facing (Load Balancer / Web Servers)
# ---------------------------------------------------------------------------
resource "aws_security_group" "web" {
  name        = "${var.project_name}-${var.environment}-sg-web"
  description = "Web tier: Allow HTTP/HTTPS from internet"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-sg-web"
    Tier = "web"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# App Tier Security Group — Private (Application Servers)
# ---------------------------------------------------------------------------
resource "aws_security_group" "app" {
  name        = "${var.project_name}-${var.environment}-sg-app"
  description = "App tier: Allow traffic only from Web tier"
  vpc_id      = var.vpc_id

  ingress {
    description     = "App traffic from Web tier"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  ingress {
    description     = "HTTPS from Web tier"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  egress {
    description = "HTTPS outbound via NAT"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP outbound via NAT"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-sg-app"
    Tier = "app"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# DB Tier Security Group — Most restrictive (RDS)
# ---------------------------------------------------------------------------
resource "aws_security_group" "db" {
  name        = "${var.project_name}-${var.environment}-sg-db"
  description = "DB tier: Allow DB traffic only from App tier"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-sg-db"
    Tier = "db"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Security Group Rules — App <-> DB cross-references
# Defined as separate resources to avoid circular dependency between
# aws_security_group.app and aws_security_group.db
# ---------------------------------------------------------------------------
resource "aws_security_group_rule" "app_to_db_mysql" {
  type                     = "egress"
  description              = "MySQL to DB tier"
  from_port                = 3306
  to_port                  = 3306
  protocol                 = "tcp"
  security_group_id        = aws_security_group.app.id
  source_security_group_id = aws_security_group.db.id
}

resource "aws_security_group_rule" "app_to_db_postgres" {
  type                     = "egress"
  description              = "PostgreSQL to DB tier"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  security_group_id        = aws_security_group.app.id
  source_security_group_id = aws_security_group.db.id
}

resource "aws_security_group_rule" "db_from_app_mysql" {
  type                     = "ingress"
  description              = "MySQL from App tier"
  from_port                = 3306
  to_port                  = 3306
  protocol                 = "tcp"
  security_group_id        = aws_security_group.db.id
  source_security_group_id = aws_security_group.app.id
}

resource "aws_security_group_rule" "db_from_app_postgres" {
  type                     = "ingress"
  description              = "PostgreSQL from App tier"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  security_group_id        = aws_security_group.db.id
  source_security_group_id = aws_security_group.app.id
}

resource "aws_security_group_rule" "db_egress_to_app" {
  type                     = "egress"
  description              = "Response traffic to App tier"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "tcp"
  security_group_id        = aws_security_group.db.id
  source_security_group_id = aws_security_group.app.id
}

# ---------------------------------------------------------------------------
# Bastion Host Security Group — Admin access (use SSM in prod)
# ---------------------------------------------------------------------------
resource "aws_security_group" "bastion" {
  name        = "${var.project_name}-${var.environment}-sg-bastion"
  description = "Bastion: SSH access for connectivity testing (demo only)"
  vpc_id      = var.vpc_id

  # NOTE: In production use AWS Systems Manager Session Manager instead of SSH
  ingress {
    description = "SSH - restrict to your corporate CIDR in production"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8"]
  }

  egress {
    description = "All outbound for connectivity testing"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-sg-bastion"
    Tier = "management"
  }
}
