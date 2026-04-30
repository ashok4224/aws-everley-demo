##############################################################################
# modules/eks/outputs.tf
# Everley Insurance - EKS Module Outputs
##############################################################################

output "cluster_name" {
  description = "EKS cluster name"
  value       = aws_eks_cluster.main.name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint (use with kubectl)"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_ca" {
  description = "EKS cluster certificate authority data (base64)"
  value       = aws_eks_cluster.main.certificate_authority[0].data
  sensitive   = true
}

output "oidc_provider_arn" {
  description = "OIDC provider ARN (used to create IRSA roles for service accounts)"
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "alb_dns_name" {
  description = "Public ALB DNS name — open http://<dns> to reach your app"
  value       = aws_lb.eks.dns_name
}

output "node_group_role_arn" {
  description = "EKS node group IAM role ARN"
  value       = aws_iam_role.eks_nodes.arn
}
