output "vpc_id" {
  description = "区域 Runner VPC ID"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "区域 Runner VPC CIDR"
  value       = aws_vpc.this.cidr_block
}

output "subnet_id" {
  description = "区域 Runner 公共子网 ID"
  value       = aws_subnet.this.id
}

output "subnet_cidr" {
  description = "区域 Runner 公共子网 CIDR"
  value       = aws_subnet.this.cidr_block
}

output "security_group_id" {
  description = "区域 Runner 安全组 ID"
  value       = aws_security_group.this.id
}

output "internet_gateway_id" {
  description = "区域 Runner 互联网网关 ID"
  value       = aws_internet_gateway.this.id
}

output "route_table_id" {
  description = "区域 Runner 路由表 ID"
  value       = aws_route_table.this.id
}

# 汇总输出，供根模块按区域聚合
output "summary" {
  description = "区域 Runner 网络信息汇总"
  value = {
    vpc_id            = aws_vpc.this.id
    vpc_cidr          = aws_vpc.this.cidr_block
    subnet_id         = aws_subnet.this.id
    subnet_cidr       = aws_subnet.this.cidr_block
    security_group_id = aws_security_group.this.id
  }
}
