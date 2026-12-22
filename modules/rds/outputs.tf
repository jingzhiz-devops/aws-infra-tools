# RDS 实例标识符
output "identifier" {
  description = "RDS 实例标识符"
  value       = aws_db_instance.this.identifier
}

# RDS 实例 ARN
output "db_instance_arn" {
  description = "RDS 实例 ARN"
  value       = aws_db_instance.this.arn
}

# RDS 连接端点（address:port）
output "endpoint" {
  description = "RDS 连接端点（address:port）"
  value       = aws_db_instance.this.endpoint
}

# RDS 实例地址
output "address" {
  description = "RDS 实例地址（不含端口）"
  value       = aws_db_instance.this.address
}

# RDS 监听端口
output "port" {
  description = "RDS 监听端口"
  value       = aws_db_instance.this.port
}

# RDS 安全组 ID
output "security_group_id" {
  description = "RDS 实例安全组 ID"
  value       = aws_security_group.this.id
}

# DB 子网组名称
output "db_subnet_group_name" {
  description = "DB 子网组名称"
  value       = aws_db_subnet_group.this.name
}

# 主用户密码 secret ARN（AWS Secrets Manager）
output "master_user_secret_arn" {
  description = "AWS Secrets Manager 中主用户密码的 secret ARN"
  value       = try(aws_db_instance.this.master_user_secret[0].secret_arn, null)
}
