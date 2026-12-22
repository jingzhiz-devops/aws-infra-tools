# DocumentDB 集群标识符
output "identifier" {
  description = "DocumentDB 集群标识符"
  value       = aws_docdb_cluster.this.cluster_identifier
}

# DocumentDB 集群 ARN
output "cluster_arn" {
  description = "DocumentDB 集群 ARN"
  value       = aws_docdb_cluster.this.arn
}

# 集群连接地址（不含端口）
output "address" {
  description = "DocumentDB 集群地址（不含端口）"
  value       = aws_docdb_cluster.this.endpoint
}

# 监听端口
output "port" {
  description = "DocumentDB 监听端口"
  value       = aws_docdb_cluster.this.port
}

# 集群连接端点（address:port）
output "endpoint" {
  description = "DocumentDB 连接端点（address:port）"
  value       = "${aws_docdb_cluster.this.endpoint}:${aws_docdb_cluster.this.port}"
}

# 只读端点（读副本）
output "reader_endpoint" {
  description = "DocumentDB 只读端点"
  value       = aws_docdb_cluster.this.reader_endpoint
}

# 安全组 ID
output "security_group_id" {
  description = "DocumentDB 安全组 ID"
  value       = aws_security_group.this.id
}

# 子网组名称
output "db_subnet_group_name" {
  description = "DocumentDB 子网组名称"
  value       = aws_docdb_subnet_group.this.name
}

# 主用户密码 secret ARN（AWS Secrets Manager）
output "master_user_secret_arn" {
  description = "AWS Secrets Manager 中主用户密码的 secret ARN"
  value       = try(aws_docdb_cluster.this.master_user_secret[0].secret_arn, null)
}
