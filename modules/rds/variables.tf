# RDS 实例标识符（区域唯一，1-63 位字母/数字/连字符，以字母开头）
variable "identifier" {
  description = "RDS 实例标识符，如 pg-prod-usw2-saas"
  type        = string
}

# Environment（标签）
variable "env" {
  description = "环境名称，用于资源标签"
  type        = string
}

# Type（标签）
variable "type" {
  description = "环境类型，用于资源标签"
  type        = string
}

# 关联集群名称（标签）
variable "cluster_name" {
  description = "所属 EKS 集群名称，用于资源标签"
  type        = string
}

variable "engine" {
  description = "引擎类型：mysql 或 postgres"
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["mysql", "postgres"], var.engine)
    error_message = "engine 仅支持 mysql 或 postgres。"
  }
}

variable "engine_version" {
  description = "引擎版本，如 \"17.6\"（PostgreSQL）、\"8.4.8\"（MySQL）；省略使用 AWS 默认版本"
  type        = string
  default     = null
}

variable "instance_class" {
  description = "实例规格，如 db.t4g.small（Graviton）"
  type        = string
  default     = "db.t4g.small"
}

variable "port" {
  description = "监听端口；省略时按引擎默认（MySQL 3306 / PostgreSQL 5432）"
  type        = number
  default     = null

  validation {
    condition     = var.port == null || (var.port >= 1150 && var.port <= 65535)
    error_message = "port 需在 1150-65535 之间，或省略使用引擎默认端口。"
  }
}

variable "allocated_storage" {
  description = "分配存储（GB）"
  type        = number
  default     = 20

  validation {
    condition     = var.allocated_storage >= 20
    error_message = "allocated_storage 不能小于 20（GB）。"
  }
}

variable "max_allocated_storage" {
  description = "存储自动扩容上限（GB）；省略不启用（存储只能扩不能缩）"
  type        = number
  default     = null

  validation {
    condition     = var.max_allocated_storage == null || var.max_allocated_storage >= var.allocated_storage
    error_message = "max_allocated_storage 需大于等于 allocated_storage。"
  }
}

variable "storage_type" {
  description = "存储类型：gp2、gp3、io1、io2"
  type        = string
  default     = "gp3"

  validation {
    condition     = contains(["gp2", "gp3", "io1", "io2"], var.storage_type)
    error_message = "storage_type 仅支持 gp2、gp3、io1、io2。"
  }
}

variable "iops" {
  description = "预置 IOPS（仅 io1 / io2 需要）"
  type        = number
  default     = null
}

variable "storage_encrypted" {
  description = "是否加密存储（默认开启）"
  type        = bool
  default     = true
}

variable "kms_key_arn" {
  description = "存储加密 KMS Key ARN；省略使用 AWS 托管 RDS 密钥"
  type        = string
  default     = null
}

variable "username" {
  description = "主用户名（master user）"
  type        = string
}

variable "db_name" {
  description = "初始数据库名；省略则不创建默认库"
  type        = string
  default     = null
}

variable "backup_retention_period" {
  description = "自动备份保留天数（0 关闭自动备份；1-35 为保留天数）"
  type        = number
  default     = 0

  validation {
    condition     = var.backup_retention_period >= 0 && var.backup_retention_period <= 35
    error_message = "backup_retention_period 取值需在 0-35 之间（0 表示关闭自动备份）。"
  }
}

variable "backup_window" {
  description = "每日备份窗口（UTC），如 \"03:00-04:00\""
  type        = string
  default     = null
}

variable "maintenance_window" {
  description = "维护窗口（UTC），如 \"sun:04:00-sun:05:00\""
  type        = string
  default     = null
}

variable "multi_az" {
  description = "是否启用 Multi-AZ（生产建议 true）"
  type        = bool
  default     = false
}

variable "publicly_accessible" {
  description = "是否公网可访问（默认 false，仅内网访问）"
  type        = bool
  default     = false
}

variable "auto_minor_version_upgrade" {
  description = "是否自动小版本升级（默认 false，避免维护窗口内自动升级导致不可用）"
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "是否立即应用变更（默认 false，在维护窗口应用）"
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "是否启用删除保护（生产建议 true）"
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "删除时是否跳过最终快照（开发/测试可 true；生产建议 false）"
  type        = bool
  default     = false
}

variable "final_snapshot_identifier" {
  description = "最终快照名（skip_final_snapshot = false 时生效）；省略为 <identifier>-final-snapshot"
  type        = string
  default     = null
}

variable "parameter_group_family" {
  description = "参数组族（如 postgres17 / mysql8.4）；省略时由 engine + engine_version 推导"
  type        = string
  default     = null
}

variable "parameter_group_parameters" {
  description = "自定义参数 map（如 { character_set_server = \"utf8mb4\" }）；非空时创建独立参数组"
  type        = map(string)
  default     = {}
}

variable "master_user_secret_kms_key_id" {
  description = "主用户密码 secret 的 KMS Key ID；省略使用 AWS 托管密钥"
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "所属 VPC ID"
  type        = string
}

variable "vpc_cidr" {
  description = "所属 VPC CIDR（默认放行其访问数据库端口）"
  type        = string
}

variable "subnet_ids" {
  description = "DB 子网组使用的私有子网 ID 列表（至少 2 个不同可用区）"
  type        = list(string)

  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "subnet_ids 至少需要 2 个不同可用区的子网（Multi-AZ / DB 子网组要求）。"
  }
}

variable "vpc_security_group_ids" {
  description = "额外附加到实例的安全组 ID 列表"
  type        = list(string)
  default     = []
}

variable "allowed_cidr_blocks" {
  description = "除 VPC 网段外额外放行的来源 CIDR 列表（如 10.3.0.0/16、203.0.113.10/32）"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : can(cidrnetmask(c))])
    error_message = "allowed_cidr_blocks 必须为合法的 IPv4 CIDR（如 10.3.0.0/16、203.0.113.10/32）。"
  }
}

variable "tags" {
  description = "附加资源标签"
  type        = map(string)
  default     = {}
}
