locals {
  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }

  # 端口：显式配置优先，否则按引擎默认（MySQL 3306 / PostgreSQL 5432）
  default_port = var.engine == "postgres" ? 5432 : 3306
  port         = coalesce(var.port, local.default_port)

  # 参数组族：显式配置优先；否则由 engine + engine_version 推导（postgres17 / mysql8.4）
  # 注意：两者均未提供时为 null（coalesce(null, null) 会报错，故使用嵌套条件表达式）
  parameter_group_family = (
    var.parameter_group_family != null
    ? var.parameter_group_family
    : var.engine_version == null ? null : (
      var.engine == "postgres"
      ? "postgres${split(".", var.engine_version)[0]}"
      : "mysql${join(".", slice(split(".", var.engine_version), 0, 2))}"
    )
  )

  # 最终快照名：skip_final_snapshot = false 时使用，显式配置优先
  final_snapshot_identifier = coalesce(
    var.final_snapshot_identifier,
    "${var.identifier}-final-snapshot"
  )
}

# DB 子网组（使用所属集群 VPC 的私有子网，跨 AZ 高可用）
resource "aws_db_subnet_group" "this" {
  name       = "${var.identifier}-subnet-group"
  subnet_ids = var.subnet_ids

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-subnet-group"
  })
}

# 每个实例独立安全组：仅放行数据库端口（VPC 网段 + 额外 CIDR），出站全通
resource "aws_security_group" "this" {
  name        = "${var.identifier}-sg"
  description = "Security group for RDS ${var.identifier}"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.identifier}-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "from_vpc_cidr" {
  security_group_id = aws_security_group.this.id
  description       = "Allow database access from within the VPC"
  cidr_ipv4         = var.vpc_cidr
  from_port         = local.port
  to_port           = local.port
  ip_protocol       = "tcp"

  tags = merge(local.common_tags, {
    Name = "${var.identifier}-sg-ingress-vpc"
  })
}

resource "aws_vpc_security_group_ingress_rule" "from_allowed_cidrs" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "Allow database access from ${each.value}"
  cidr_ipv4         = each.value
  from_port         = local.port
  to_port           = local.port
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

# 自定义参数组（仅在提供 parameter_group_parameters 时创建）
resource "aws_db_parameter_group" "this" {
  count = length(var.parameter_group_parameters) > 0 ? 1 : 0

  name   = "${var.identifier}-pg"
  family = local.parameter_group_family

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
      error_message = "提供 parameter_group_parameters 时必须能确定参数组族：请显式填写 parameter_group_family，或提供 engine_version（如 postgres \"17.6\" / mysql \"8.4.8\"）。"
    }
  }
}

# RDS 实例
resource "aws_db_instance" "this" {
  identifier = var.identifier
  engine     = var.engine
  port       = local.port

  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = var.storage_type
  iops                  = var.iops
  storage_encrypted     = var.storage_encrypted
  kms_key_id            = var.kms_key_arn

  username = var.username
  db_name  = var.db_name

  # 主用户密码由 AWS 托管并存入 Secrets Manager（state 中不保存明文密码）
  manage_master_user_password   = true
  master_user_secret_kms_key_id = var.master_user_secret_kms_key_id

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = concat([aws_security_group.this.id], var.vpc_security_group_ids)
  publicly_accessible    = var.publicly_accessible

  backup_retention_period = var.backup_retention_period
  backup_window           = var.backup_window
  maintenance_window      = var.maintenance_window

  multi_az                   = var.multi_az
  auto_minor_version_upgrade = var.auto_minor_version_upgrade
  apply_immediately          = var.apply_immediately
  deletion_protection        = var.deletion_protection

  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : local.final_snapshot_identifier

  parameter_group_name = try(aws_db_parameter_group.this[0].name, null)

  tags = merge(local.common_tags, var.tags, {
    Name = var.identifier
  })
}
