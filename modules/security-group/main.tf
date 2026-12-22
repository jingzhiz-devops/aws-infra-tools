locals {
  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }
}

# Security Group for EKS Worker Nodes
resource "aws_security_group" "eks_security_group" {
  name   = var.security_group_name
  vpc_id = var.vpc_id

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-EKS-security-group"
  })
}

# 仅允许 VPC 内部（节点之间、控制平面 ENI）流量入站，避免向公网暴露所有端口
resource "aws_vpc_security_group_ingress_rule" "from_vpc_cidr" {
  security_group_id = aws_security_group.eks_security_group.id
  description       = "Allow all traffic from within the VPC"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-EKS-security-group-ingress"
  })
}

# 允许所有出站 IPv4 流量（拉取镜像、访问 EKS API 等）
resource "aws_vpc_security_group_egress_rule" "all_ipv4" {
  security_group_id = aws_security_group.eks_security_group.id
  description       = "Allow all outbound IPv4 traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-EKS-security-group-egress"
  })
}
