locals {
  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }

  # 参数组族：显式配置优先；否则由 engine_version 推导（如 8.0.0 -> docdb8.0）
  parameter_group_family = (
    var.parameter_group_family != null
    ? var.parameter_group_family
    : var.engine_version == null ? null : "docdb${join(".", slice(split(".", var.engine_version), 0, 2))}"
  )

  # 最终快照名：skip_final_snapshot = false 时使用，显式配置优先
  final_snapshot_identifier = coalesce(
    var.final_snapshot_identifier,
    "${var.identifier}-final-snapshot"
  )

  # 参数组名称：自定义参数组优先，否则使用外部参数组或 null
  parameter_group_name = (
    length(var.parameter_group_parameters) > 0
    ? aws_docdb_cluster_parameter_group.this[0].name
    : var.db_cluster_parameter_group_name
  )
}

# DocumentDB 子网组（使用所属集群 VPC 的私有子网，跨 AZ 高可用）
resource "aws_docdb_subnet_group" "this" {
  name        = "${var.identifier}-subnet-group"
  description = "Subnet group for DocumentDB ${var.identifier}"
  subnet_ids  = var.subnet_ids

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-subnet-group"
  })
}

# 每个集群独立安全组：仅放行数据库端口（VPC 网段 + 额外 CIDR），出站全通
resource "aws_security_group" "this" {
  name        = "${var.identifier}-sg"
  description = "Security group for DocumentDB ${var.identifier}"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "from_vpc_cidr" {
  security_group_id = aws_security_group.this.id
  description       = "Allow DocumentDB access from within the VPC"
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
  description       = "Allow DocumentDB access from ${each.value}"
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

# 自定义集群参数组（仅在提供 parameter_group_parameters 时创建）
resource "aws_docdb_cluster_parameter_group" "this" {
  count = length(var.parameter_group_parameters) > 0 ? 1 : 0

  name        = "${var.identifier}-pg"
  family      = local.parameter_group_family
  description = "Cluster parameter group for DocumentDB ${var.identifier}"

  dynamic "parameter" {
    for_each = var.parameter_group_parameters

    content {
      name  = parameter.key
      value = parameter.value
    }
  }

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-pg"
  })

  lifecycle {
    precondition {
      condition     = local.parameter_group_family != null
      error_message = "提供 parameter_group_parameters 时必须能确定参数组族：请显式填写 parameter_group_family，或提供 engine_version（如 docdb \"8.0.0\"）。"
    }
  }
}

# DocumentDB 集群
resource "aws_docdb_cluster" "this" {
  cluster_identifier = var.identifier
  engine             = "docdb"
  engine_version     = var.engine_version

  master_username = var.master_username
  # 主用户密码由 AWS 托管并存入 Secrets Manager（state 中不保存明文密码）
  manage_master_user_password = true

  port = var.port

  db_subnet_group_name   = aws_docdb_subnet_group.this.name
  vpc_security_group_ids = concat([aws_security_group.this.id], var.vpc_security_group_ids)

  storage_encrypted = var.storage_encrypted
  kms_key_id        = var.kms_key_arn

  backup_retention_period      = var.backup_retention_period
  preferred_backup_window      = var.preferred_backup_window
  preferred_maintenance_window = var.preferred_maintenance_window

  apply_immediately   = var.apply_immediately
  deletion_protection = var.deletion_protection

  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : local.final_snapshot_identifier

  enabled_cloudwatch_logs_exports = var.enabled_cloudwatch_logs_exports
  db_cluster_parameter_group_name = local.parameter_group_name

  tags = merge(local.common_tags, var.tags, {
    Name = var.identifier
  })
}

# DocumentDB 集群实例（instance_count > 1 时命名为 <identifier>-0/-1/...，与 tmk-infra 一致）
resource "aws_docdb_cluster_instance" "this" {
  count = var.instance_count

  identifier         = var.instance_count > 1 ? "${var.identifier}-${count.index}" : var.identifier
  cluster_identifier = aws_docdb_cluster.this.id
  instance_class     = var.instance_class

  apply_immediately = var.apply_immediately

  tags = merge(local.common_tags, var.tags, {
    Name = var.instance_count > 1 ? "${var.identifier}-${count.index}" : var.identifier
  })
}
