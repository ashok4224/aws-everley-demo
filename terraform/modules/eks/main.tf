##############################################################################
# modules/eks/main.tf
# Everley Insurance - EKS Module
#
# Resources:
#   - KMS CMK for EKS secrets + node EBS encryption
#   - IAM roles for cluster control plane + worker nodes
#   - EKS cluster (K8s 1.31, private+public endpoint, full logging)
#   - OIDC provider (enables IRSA — IAM Roles for Service Accounts)
#   - Launch template (IMDSv2 + EBS encrypted nodes)
#   - Managed node group (1 x t3.medium, private app subnet)
#   - Application Load Balancer (public, web subnets) → NodePort 30080
#   - Subnet tags for AWS Load Balancer Controller discovery
#
# App deployment:
#   Deploy your app as a Kubernetes Service type NodePort with nodePort: 30080
#   The ALB forwards internet traffic → port 30080 on the node → your pods
##############################################################################

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

##############################################################################
# KMS CMK — EKS secrets encryption (control plane)
##############################################################################
resource "aws_kms_key" "eks_secrets" {
  description             = "${var.project_name}-${var.environment} EKS secrets encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-secrets-key"
    Tier = "security"
  }
}

resource "aws_kms_alias" "eks_secrets" {
  name          = "alias/${var.project_name}-${var.environment}-eks-secrets"
  target_key_id = aws_kms_key.eks_secrets.key_id
}

##############################################################################
# KMS CMK — EKS node EBS encryption
# Key policy must explicitly grant the Auto Scaling service-linked role access.
# Without this, EC2 Auto Scaling cannot encrypt EBS volumes when launching nodes
# and the instances fail with Client.InvalidKMSKey.InvalidState.
##############################################################################
resource "aws_kms_key" "eks_ebs" {
  description             = "${var.project_name}-${var.environment} EKS node EBS encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # Allow root account full control (required — without this the key is unmanageable)
      {
        Sid    = "EnableRootAccountAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      # Allow EKS node role to use the key for EBS
      {
        Sid    = "AllowEKSNodeRole"
        Effect = "Allow"
        Principal = {
          AWS = aws_iam_role.eks_nodes.arn
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
          "kms:CreateGrant"
        ]
        Resource = "*"
      },
      # Allow EC2 Auto Scaling service-linked role to use the key when launching nodes
      # This is the critical grant that fixes InvalidKMSKey.InvalidState
      {
        Sid    = "AllowAutoScalingServiceRole"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
          "kms:CreateGrant"
        ]
        Resource = "*"
      },
      # Allow grants so EC2 can create grants on behalf of Auto Scaling
      {
        Sid    = "AllowGrantsForEC2"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = [
          "kms:CreateGrant",
          "kms:ListGrants",
          "kms:RevokeGrant"
        ]
        Resource = "*"
        Condition = {
          Bool = {
            "kms:GrantIsForAWSResource" = "true"
          }
        }
      }
    ]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-ebs-key"
    Tier = "security"
  }
}

resource "aws_kms_alias" "eks_ebs" {
  name          = "alias/${var.project_name}-${var.environment}-eks-ebs"
  target_key_id = aws_kms_key.eks_ebs.key_id
}

##############################################################################
# IAM — EKS Cluster Role
##############################################################################
data "aws_iam_policy_document" "eks_cluster_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eks_cluster" {
  name               = "${var.project_name}-${var.environment}-eks-cluster-role"
  assume_role_policy = data.aws_iam_policy_document.eks_cluster_assume.json

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-cluster-role"
    Tier = "security"
  }
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy" {
  role       = aws_iam_role.eks_cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

##############################################################################
# IAM — EKS Worker Node Role
##############################################################################
data "aws_iam_policy_document" "eks_node_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eks_nodes" {
  name               = "${var.project_name}-${var.environment}-eks-node-role"
  assume_role_policy = data.aws_iam_policy_document.eks_node_assume.json

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-node-role"
    Tier = "security"
  }
}

resource "aws_iam_role_policy_attachment" "eks_worker_node" {
  role       = aws_iam_role.eks_nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "eks_cni" {
  role       = aws_iam_role.eks_nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "eks_ecr_readonly" {
  role       = aws_iam_role.eks_nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

# SSM access — connect to nodes via Session Manager for debugging (no bastion needed)
resource "aws_iam_role_policy_attachment" "eks_ssm" {
  role       = aws_iam_role.eks_nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

##############################################################################
# Security Group — Application Load Balancer (public-facing)
##############################################################################
resource "aws_security_group" "alb" {
  name        = "${var.project_name}-${var.environment}-sg-eks-alb"
  description = "EKS ALB: Allow HTTP/HTTPS from internet"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound to EKS nodes"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-sg-eks-alb"
    Tier = "web"
  }
}

##############################################################################
# EKS Cluster
##############################################################################
resource "aws_eks_cluster" "main" {
  name     = "${var.project_name}-${var.environment}-eks"
  role_arn = aws_iam_role.eks_cluster.arn
  version  = var.k8s_version

  vpc_config {
    # Include both web and app subnets so the control plane can place ENIs
    subnet_ids              = concat(var.app_subnet_ids, var.web_subnet_ids)
    endpoint_private_access = true
    endpoint_public_access  = true   # Allows kubectl from outside VPC (dev convenience)
  }

  # Encrypt K8s secrets at rest with CMK (EVERLEY-009 / CKV_AWS_58)
  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.eks_secrets.arn
    }
  }

  # Enable all control plane log types (CKV_AWS_37 / EVERLEY audit requirement)
  enabled_cluster_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  tags = {
    Name = "${var.project_name}-${var.environment}-eks"
    Tier = "app"
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster_policy,
  ]
}

##############################################################################
# OIDC Provider — enables IRSA (IAM Roles for Service Accounts)
# Required for AWS Load Balancer Controller and other AWS integrations
##############################################################################
data "tls_certificate" "eks_oidc" {
  url = aws_eks_cluster.main.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "eks" {
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks_oidc.certificates[0].sha1_fingerprint]
  url             = aws_eks_cluster.main.identity[0].oidc[0].issuer

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-oidc"
    Tier = "security"
  }
}

##############################################################################
# Launch Template — IMDSv2 + encrypted EBS for worker nodes
##############################################################################
resource "aws_launch_template" "eks_nodes" {
  name_prefix = "${var.project_name}-${var.environment}-eks-node-"

  # IMDSv2 required — prevents SSRF credential theft from pods (CKV_AWS_79)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # Pods need hop limit 2 to reach IMDS
  }

  # EBS root volume — encrypted with CMK (CKV_AWS_8)
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 30
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = aws_kms_key.eks_ebs.arn
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.project_name}-${var.environment}-eks-node"
      Tier = "app"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

##############################################################################
# EKS Managed Node Group — 1 node, private app subnet
##############################################################################
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${var.project_name}-${var.environment}-node-group"
  node_role_arn   = aws_iam_role.eks_nodes.arn
  subnet_ids      = [var.app_subnet_ids[0]] # Single node — first app subnet

  instance_types = [var.node_instance_type]

  scaling_config {
    desired_size = 1
    min_size     = 1
    max_size     = 2
  }

  launch_template {
    id      = aws_launch_template.eks_nodes.id
    version = aws_launch_template.eks_nodes.latest_version
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-node-group"
    Tier = "app"
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_worker_node,
    aws_iam_role_policy_attachment.eks_cni,
    aws_iam_role_policy_attachment.eks_ecr_readonly,
    aws_iam_role_policy_attachment.eks_ssm,
    aws_kms_key.eks_ebs, # Ensure key policy is applied before nodes try to encrypt EBS
  ]
}

##############################################################################
# Security Group Rule — Allow ALB → EKS nodes on NodePort range
# Adds a rule to the EKS-managed cluster security group (applied to all nodes)
##############################################################################
resource "aws_security_group_rule" "alb_to_nodes_nodeport" {
  type                     = "ingress"
  from_port                = 30000
  to_port                  = 32767
  protocol                 = "tcp"
  security_group_id        = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
  source_security_group_id = aws_security_group.alb.id
  description              = "ALB to EKS nodes on Kubernetes NodePort range (30000-32767)"
}

##############################################################################
# Subnet Tags — AWS Load Balancer Controller discovery
# Web subnets tagged for public ALBs, app subnets for internal LBs
##############################################################################
resource "aws_ec2_tag" "web_subnet_elb" {
  count       = length(var.web_subnet_ids)
  resource_id = var.web_subnet_ids[count.index]
  key         = "kubernetes.io/role/elb"
  value       = "1"
}

resource "aws_ec2_tag" "web_subnet_cluster" {
  count       = length(var.web_subnet_ids)
  resource_id = var.web_subnet_ids[count.index]
  key         = "kubernetes.io/cluster/${aws_eks_cluster.main.name}"
  value       = "shared"
}

resource "aws_ec2_tag" "app_subnet_internal_elb" {
  count       = length(var.app_subnet_ids)
  resource_id = var.app_subnet_ids[count.index]
  key         = "kubernetes.io/role/internal-elb"
  value       = "1"
}

resource "aws_ec2_tag" "app_subnet_cluster" {
  count       = length(var.app_subnet_ids)
  resource_id = var.app_subnet_ids[count.index]
  key         = "kubernetes.io/cluster/${aws_eks_cluster.main.name}"
  value       = "shared"
}

##############################################################################
# Application Load Balancer — public-facing, web subnets
#
# Traffic flow:
#   Internet → ALB (port 80) → EKS node (NodePort 30080) → Spring Boot pods
#
# To expose your app: deploy a K8s Service with type=NodePort, nodePort=30080
##############################################################################
resource "aws_lb" "eks" {
  name                       = "${var.project_name}-${var.environment}-eks-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.web_subnet_ids # Must be 2+ subnets in different AZs
  drop_invalid_header_fields = true               # CKV_AWS_131

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-alb"
    Tier = "web"
  }
}

resource "aws_lb_target_group" "eks_app" {
  name        = "${var.project_name}-${var.environment}-eks-tg"
  port        = 30080 # Kubernetes NodePort — must match your Service spec
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    path                = "/health"
    port                = "30080"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-eks-tg"
    Tier = "web"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.eks.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.eks_app.arn
  }
}

# Auto-register EKS nodes with the ALB target group via the node group's ASG
resource "aws_autoscaling_attachment" "eks_alb" {
  autoscaling_group_name = aws_eks_node_group.main.resources[0].autoscaling_groups[0].name
  lb_target_group_arn    = aws_lb_target_group.eks_app.arn
}
