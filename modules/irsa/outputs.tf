output "role_arn" {
  description = "IRSA IAM Role ARN"
  value       = aws_iam_role.this.arn
}

output "role_name" {
  description = "IRSA IAM Role 名称"
  value       = aws_iam_role.this.name
}
