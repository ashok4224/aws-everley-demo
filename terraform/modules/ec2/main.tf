##############################################################################
# modules/ec2/main.tf
# Everley Insurance - EC2 Module
#
# Resources:
#   - KMS CMK for EBS encryption
#   - IAM role + instance profile for SSM Session Manager access (no key pair)
#   - Web server (t3.micro, public subnet) — Nginx serving React.js
#   - Elastic IP for stable web server endpoint
#   - App server (t3.small, private subnet) — Java 21 / Spring Boot
##############################################################################

##############################################################################
# Data: Latest Amazon Linux 2023 AMI (x86_64)
##############################################################################
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

##############################################################################
# KMS CMK — EBS Encryption for both instances
##############################################################################
resource "aws_kms_key" "ec2_ebs" {
  description             = "${var.project_name}-${var.environment} EC2 EBS encryption key"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = {
    Name = "${var.project_name}-${var.environment}-ec2-ebs-key"
    Tier = "security"
  }
}

resource "aws_kms_alias" "ec2_ebs" {
  name          = "alias/${var.project_name}-${var.environment}-ec2-ebs"
  target_key_id = aws_kms_key.ec2_ebs.key_id
}

##############################################################################
# IAM Role for SSM Session Manager (shared by both instances)
# No key pair needed — all access via Systems Manager console
##############################################################################
data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ssm" {
  name               = "${var.project_name}-${var.environment}-ec2-ssm-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json

  tags = {
    Name = "${var.project_name}-${var.environment}-ec2-ssm-role"
    Tier = "security"
  }
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ssm.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm" {
  name = "${var.project_name}-${var.environment}-ec2-ssm-profile"
  role = aws_iam_role.ssm.name

  tags = {
    Name = "${var.project_name}-${var.environment}-ec2-ssm-profile"
    Tier = "security"
  }
}

##############################################################################
# Web Server — React.js via Nginx (public web subnet)
##############################################################################
resource "aws_instance" "web" {
  ami                         = data.aws_ami.amazon_linux_2023.id
  instance_type               = var.web_instance_type
  subnet_id                   = var.web_subnet_id
  vpc_security_group_ids      = [var.sg_web_id]
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  associate_public_ip_address = true # Elastic IP attached below

  # IMDSv2 required — prevents SSRF metadata credential theft
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    encrypted             = true
    kms_key_id            = aws_kms_key.ec2_ebs.arn
    delete_on_termination = true
  }

  # Install Nginx and serve a React.js placeholder app
  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -ex

    # System update
    dnf update -y

    # Install Nginx
    dnf install -y nginx

    # Start and enable Nginx
    systemctl start nginx
    systemctl enable nginx

    # Create web root with React.js placeholder
    mkdir -p /var/www/html
    cat > /var/www/html/index.html << 'HTMLEOF'
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8">
      <meta name="viewport" content="width=device-width, initial-scale=1.0">
      <title>Everley Insurance Portal</title>
      <style>
        body { font-family: Arial, sans-serif; max-width: 800px; margin: 80px auto; padding: 0 20px; }
        h1 { color: #1a5276; }
        .badge { background: #27ae60; color: white; padding: 4px 12px; border-radius: 12px; font-size: 14px; }
      </style>
    </head>
    <body>
      <h1>Everley Insurance – Customer Portal</h1>
      <p><span class="badge">Web Tier – Running</span></p>
      <p>React.js production build will be deployed here via CI/CD.</p>
      <p>App API: connect to App tier on port 8080 (private subnet).</p>
    </body>
    </html>
    HTMLEOF

    # Configure Nginx to serve the React SPA
    cat > /etc/nginx/conf.d/react-app.conf << 'NGINXEOF'
    server {
        listen 80 default_server;
        server_name _;
        root /var/www/html;
        index index.html;

        location / {
            try_files $uri $uri/ /index.html;
        }

        location /health {
            return 200 "ok";
            add_header Content-Type text/plain;
        }
    }
    NGINXEOF

    # Remove default Nginx welcome page
    rm -f /etc/nginx/conf.d/default.conf

    # Validate config and reload
    nginx -t && systemctl reload nginx

    echo "Web server setup complete" >> /var/log/userdata.log
  EOF
  )

  tags = {
    Name = "${var.project_name}-${var.environment}-web-server"
    Tier = "web"
  }
}

# Elastic IP — stable public endpoint for the React app
resource "aws_eip" "web" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-${var.environment}-web-eip"
    Tier = "web"
  }
}

resource "aws_eip_association" "web" {
  instance_id   = aws_instance.web.id
  allocation_id = aws_eip.web.id
}

##############################################################################
# App Server — Spring Boot / Java 21 (private app subnet)
##############################################################################
resource "aws_instance" "app" {
  ami                         = data.aws_ami.amazon_linux_2023.id
  instance_type               = var.app_instance_type
  subnet_id                   = var.app_subnet_id
  vpc_security_group_ids      = [var.sg_app_id]
  iam_instance_profile        = aws_iam_instance_profile.ssm.name
  associate_public_ip_address = false # Private subnet — no public IP

  # IMDSv2 required
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30
    encrypted             = true
    kms_key_id            = aws_kms_key.ec2_ebs.arn
    delete_on_termination = true
  }

  # Install Java 21 (Amazon Corretto) and set up Spring Boot systemd service
  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -ex

    # System update
    dnf update -y

    # Install Amazon Corretto 21 (Java 21 LTS)
    dnf install -y java-21-amazon-corretto-headless

    # Verify Java installation
    java -version

    # Create dedicated spring app user (non-root, no login shell)
    useradd -r -s /bin/false springapp

    # Create application directories
    mkdir -p /opt/springapp/logs /opt/springapp/config
    chown -R springapp:springapp /opt/springapp

    # Create systemd service unit for the Spring Boot app
    cat > /etc/systemd/system/springapp.service << 'UNITEOF'
    [Unit]
    Description=Everley Insurance Spring Boot Application
    After=network.target

    [Service]
    Type=simple
    User=springapp
    WorkingDirectory=/opt/springapp
    ExecStart=/usr/bin/java -Xms256m -Xmx512m -jar /opt/springapp/app.jar --spring.profiles.active=dev
    Restart=on-failure
    RestartSec=10
    StandardOutput=append:/opt/springapp/logs/app.log
    StandardError=append:/opt/springapp/logs/app.log
    Environment=JAVA_HOME=/usr/lib/jvm/java-21-amazon-corretto

    [Install]
    WantedBy=multi-user.target
    UNITEOF

    systemctl daemon-reload
    # Service is enabled but won't start until app.jar is deployed via CI/CD
    systemctl enable springapp

    echo "Java 21 setup complete. Deploy app.jar to /opt/springapp/ to start service." > /opt/springapp/logs/install.log
    chown springapp:springapp /opt/springapp/logs/install.log

    echo "App server setup complete" >> /var/log/userdata.log
  EOF
  )

  tags = {
    Name = "${var.project_name}-${var.environment}-app-server"
    Tier = "app"
  }
}
