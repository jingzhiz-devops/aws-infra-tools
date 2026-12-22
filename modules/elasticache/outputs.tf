# ElastiCache 复制组标识符
output "identifier" {
  description = "ElastiCache 复制组标识符"
  value       = aws_elasticache_replication_group.this.replication_group_id
}

# 主节点连接地址
output "primary_endpoint_address" {
  description = "ElastiCache 主节点写端点地址"
  value       = aws_elasticache_replication_group.this.primary_endpoint_address
}

# 只读端点地址
output "reader_endpoint_address" {
  description = "ElastiCache 只读端点地址"
  value       = aws_elasticache_replication_group.this.reader_endpoint_address
}

# 监听端口
output "port" {
  description = "ElastiCache 监听端口"
  value       = aws_elasticache_replication_group.this.port
}

# 安全组 ID
output "security_group_id" {
  description = "ElastiCache 安全组 ID"
  value       = aws_security_group.this.id
}

# 子网组名称
output "subnet_group_name" {
  description = "ElastiCache 子网组名称"
  value       = aws_elasticache_subnet_group.this.name
}

# Auth Token secret ARN（仅开启 TLS 时创建）
output "auth_token_secret_arn" {
  description = "AWS Secrets Manager 中 Auth Token（JSON {username, password}）的 secret ARN；未开启 TLS 时为 null"
  value       = try(aws_secretsmanager_secret.auth_token[0].arn, null)
}
