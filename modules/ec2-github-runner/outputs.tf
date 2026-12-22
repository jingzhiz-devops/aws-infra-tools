output "iam_user_name" {
  description = "Runner IAM 用户名"
  value       = aws_iam_user.this.name
}

output "iam_user_arn" {
  description = "Runner IAM 用户 ARN"
  value       = aws_iam_user.this.arn
}

output "iam_policy_arn" {
  description = "Runner IAM Policy ARN"
  value       = aws_iam_policy.this.arn
}

output "secret_name" {
  description = "存放 Runner Access Key 的 Secrets Manager Secret 名称"
  value       = aws_secretsmanager_secret.credentials.name
}

output "secret_arn" {
  description = "存放 Runner Access Key 的 Secrets Manager Secret ARN"
  value       = aws_secretsmanager_secret.credentials.arn
}
