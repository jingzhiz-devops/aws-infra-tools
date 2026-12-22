locals {
  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }

  # 静态加密：显式配置优先，否则与 TLS 设置保持一致
  at_rest_encryption_enabled = coalesce(var.at_rest_encryption_enabled, var.transit_encryption_enabled)
}

# ElastiCache 子网组（使用所属集群 VPC 的私有子网，跨 AZ 高可用）
resource "aws_elasticache_subnet_group" "this" {
  name        = "${var.identifier}-subnet-group"
  description = "Subnet group for ElastiCache ${var.identifier}"
  subnet_ids  = var.subnet_ids

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-subnet-group"
  })
}

# 每个复制组独立安全组：仅放行缓存端口（VPC 网段 + 额外 CIDR），出站全通
resource "aws_security_group" "this" {
  name        = "${var.identifier}-sg"
  description = "Security group for ElastiCache ${var.identifier}"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "from_vpc_cidr" {
  security_group_id = aws_security_group.this.id
  description       = "Allow cache access from within the VPC"
  cidr_ipv4         = var.vpc_cidr
  from_port         = var.port
  to_port           = var.port
  ip_protocol       = "tcp"

  tags = merge(local.common_tags, {
    Name = "${var.identifier}-sg-ingress-vpc"
  })
}

resource "aws_vpc_security_group_ingress_rule" "from_allowed_cidrs" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "Allow cache access from ${each.value}"
  cidr_ipv4         = each.value
  from_port         = var.port
  to_port           = var.port
  ip_protocol       = "tcp"

  tags = merge(local.common_tags, {
    Name = "${var.identifier}-sg-ingress"
  })
}

resource "aws_vpc_security_group_egress_rule" "all_ipv4" {
  security_group_id = aws_security_group.this.id
  description       = "Allow all outbound IPv4 traffic"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"

  tags = merge(local.common_tags, {
    Name = "${var.identifier}-sg-egress"
  })
}

# 开启 TLS 时生成 Auth Token（40 位无特殊字符，与 tmk-infra 一致），并存入 Secrets Manager
resource "random_password" "auth_token" {
  count = var.transit_encryption_enabled ? 1 : 0

  length      = 40
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "auth_token" {
  count = var.transit_encryption_enabled ? 1 : 0

  name_prefix = "elasticache-${var.identifier}-"
  description = "Auth token for ElastiCache ${var.identifier}"

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-auth-token"
  })
}

resource "aws_secretsmanager_secret_version" "auth_token" {
  count = var.transit_encryption_enabled ? 1 : 0

  secret_id = aws_secretsmanager_secret.auth_token[0].id
  secret_string = jsonencode({
    username = "default"
    password = random_password.auth_token[0].result
  })
}

# ElastiCache 复制组（Valkey / Redis）
resource "aws_elasticache_replication_group" "this" {
  replication_group_id = var.identifier
  description          = "ElastiCache ${var.identifier} replication group"

  engine         = var.engine
  engine_version = var.engine_version
  node_type      = var.node_type
  port           = var.port

  num_cache_clusters         = var.num_cache_clusters
  automatic_failover_enabled = var.automatic_failover_enabled
  multi_az_enabled           = var.multi_az_enabled

  subnet_group_name  = aws_elasticache_subnet_group.this.name
  security_group_ids = concat([aws_security_group.this.id], var.vpc_security_group_ids)

  transit_encryption_enabled = var.transit_encryption_enabled
  at_rest_encryption_enabled = local.at_rest_encryption_enabled
  kms_key_id                 = var.kms_key_id
  auth_token                 = var.transit_encryption_enabled ? random_password.auth_token[0].result : null

  auto_minor_version_upgrade = var.auto_minor_version_upgrade
  apply_immediately          = var.apply_immediately
  maintenance_window         = var.maintenance_window
  snapshot_retention_limit   = var.snapshot_retention_limit
  snapshot_window            = var.snapshot_window

  tags = merge(local.common_tags, var.tags, {
    Name = var.identifier
  })

  lifecycle {
    precondition {
      condition     = var.num_cache_clusters >= 2 || (!var.automatic_failover_enabled && !var.multi_az_enabled)
      error_message = "num_cache_clusters < 2 时必须同时设置 automatic_failover_enabled = false 与 multi_az_enabled = false。"
    }

    precondition {
      condition     = !var.multi_az_enabled || var.automatic_failover_enabled
      error_message = "multi_az_enabled = true 需要同时开启 automatic_failover_enabled。"
    }

    precondition {
      condition     = var.kms_key_id == null || local.at_rest_encryption_enabled
      error_message = "设置 kms_key_id 时需要开启 at_rest_encryption_enabled。"
    }
  }
}
