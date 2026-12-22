# EKS Cluster ID（兼容原有 output 名称）
output "aws_eks_cluster_name" {
  description = "EKS 集群 ID"
  value       = aws_eks_cluster.eks.id
}

output "cluster_name" {
  description = "EKS 集群名称"
  value       = aws_eks_cluster.eks.name
}

output "cluster_version" {
  description = "EKS 控制平面声明的 Kubernetes 版本"
  value       = aws_eks_cluster.eks.version
}

output "cluster_endpoint" {
  description = "EKS 控制平面 API Endpoint"
  value       = aws_eks_cluster.eks.endpoint
}

output "oidc_provider_arn" {
  description = "EKS OIDC Provider ARN"
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "oidc_issuer_url" {
  description = "EKS OIDC Issuer URL"
  value       = aws_eks_cluster.eks.identity[0].oidc[0].issuer
}

output "cluster_admin_role_arn" {
  description = "集群管理 IAM Role ARN（EKS Access Entry: AmazonEKSClusterAdminPolicy）；未启用时为 null"
  value       = var.admin_role_name == null ? null : aws_iam_role.cluster_admin[0].arn
}

output "cluster_admin_user_name" {
  description = "集群管理接入 IAM User 名称（可 AssumeRole 到集群管理 Role）；未启用时为 null"
  value       = var.admin_user_name == null ? null : aws_iam_user.cluster_admin[0].name
}

output "cluster_admin_access_key_id" {
  description = "集群管理接入 IAM User 的 Access Key ID；未启用时为 null"
  value       = var.admin_user_name == null ? null : aws_iam_access_key.cluster_admin[0].id
  sensitive   = true
}

output "cluster_admin_access_key_secret" {
  description = "集群管理接入 IAM User 的 Secret Access Key；未启用时为 null"
  value       = var.admin_user_name == null ? null : aws_iam_access_key.cluster_admin[0].secret
  sensitive   = true
}
