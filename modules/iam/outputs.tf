# IAM Worker Node Instance Profile
output "instance_profile" {
  description = "Worker Node Instance Profile 名称"
  value       = aws_iam_instance_profile.worker.name
}

# IAM Role Master's ARN
output "master_arn" {
  description = "EKS 控制平面 IAM Role ARN"
  value       = aws_iam_role.master.arn
}

# IAM Role Worker's ARN
output "worker_arn" {
  description = "Worker Node IAM Role ARN"
  value       = aws_iam_role.worker.arn
}

# Cluster Autoscaler Policy ARN（供 IRSA Role 绑定）
output "autoscaler_policy_arn" {
  description = "Cluster Autoscaler IAM Policy ARN"
  value       = aws_iam_policy.autoscaler.arn
}
