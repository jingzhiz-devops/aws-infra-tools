locals {
  prefix = "${var.tag_prefix}-${var.region}"

  # 模块不使用根 Provider 的 default_tags（根通过 provider 别名传入），因此在此显式合并全部标签
  common_tags = merge({
    ManagedBy = var.tag_prefix
    Project   = "aws-ec2-github-runner"
    Region    = var.region
  }, var.tags)
}

# 每个区域一套最小 VPC（参考 tmk-infra pkg/aws/ec2-github-runner/vpc.go）
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-vpc"
  })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-igw"
  })

  depends_on = [aws_vpc.this]
}

resource "aws_subnet" "this" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.subnet_cidr
  map_public_ip_on_launch = true

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-subnet"
  })

  depends_on = [aws_vpc.this]
}

resource "aws_route_table" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-rt"
  })

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route" "default" {
  route_table_id         = aws_route_table.this.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "this" {
  subnet_id      = aws_subnet.this.id
  route_table_id = aws_route_table.this.id
}

# Runner 安全组：仅出站全通，不开放任何入站（Runner 由 GitHub Actions 通过 SSM/脚本自行管理，无需外部访问）
resource "aws_security_group" "this" {
  name        = "${local.prefix}-sg"
  description = "Security group for GitHub Actions EC2 runners - egress only"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-sg"
  })
}

resource "aws_vpc_security_group_egress_rule" "all_ipv4" {
  security_group_id = aws_security_group.this.id
  description       = "Allow all outbound IPv4 traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"

  tags = merge(local.common_tags, {
    Name = "${local.prefix}-sg-egress"
  })
}
