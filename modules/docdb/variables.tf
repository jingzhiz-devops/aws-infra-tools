# DocumentDB 集群标识符（区域唯一，1-63 位字母/数字/连字符，以字母开头）
variable "identifier" {
  description = "DocumentDB 集群标识符，如 docdb-prod-apse1-zadig"
  type        = string

  validation {
    condition     = length(var.identifier) <= 63 && can(regex("^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)*$", var.identifier))
    error_message = "identifier 必须为 1-63 位字母/数字/连字符，以字母开头、不以连字符结尾且不含连续连字符。"
  }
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

variable "engine_version" {
  description = "DocumentDB 引擎版本，如 \"8.0.0\" / \"5.0.0\"；省略使用 AWS 默认版本"
  type        = string
  default     = null
}

variable "instance_class" {
  description = "实例规格，如 db.t4g.medium（Graviton）"
  type        = string
  default     = "db.t4g.medium"
}

variable "instance_count" {
  description = "集群实例数量（1-16；生产建议 >= 2 实现跨 AZ 高可用）"
  type        = number
  default     = 1

  validation {
    condition     = var.instance_count >= 1 && var.instance_count <= 16
    error_message = "instance_count 取值需在 1-16 之间。"
  }
}

variable "master_username" {
  description = "主用户名（master user）"
  type        = string
}

variable "port" {
  description = "监听端口（默认 27017）"
  type        = number
  default     = 27017

  validation {
    condition     = var.port >= 1150 && var.port <= 65535
    error_message = "port 需在 1150-65535 之间。"
  }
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

variable "preferred_backup_window" {
  description = "每日备份窗口（UTC），如 \"03:00-04:00\""
  type        = string
  default     = null
}

variable "preferred_maintenance_window" {
  description = "维护窗口（UTC），如 \"sun:04:00-sun:05:00\""
  type        = string
  default     = null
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

variable "storage_encrypted" {
  description = "是否加密存储（默认开启）"
  type        = bool
  default     = true
}

variable "kms_key_arn" {
  description = "存储加密 KMS Key ARN；省略使用 AWS 托管密钥（需 storage_encrypted = true）"
  type        = string
  default     = null
}

variable "apply_immediately" {
  description = "是否立即应用变更（默认 false，在维护窗口应用）"
  type        = bool
  default     = false
}

variable "enabled_cloudwatch_logs_exports" {
  description = "导出到 CloudWatch Logs 的日志类型列表：audit、profiler、error"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for l in var.enabled_cloudwatch_logs_exports : contains(["audit", "profiler", "error"], l)])
    error_message = "enabled_cloudwatch_logs_exports 仅支持 audit、profiler、error。"
  }
}

variable "db_cluster_parameter_group_name" {
  description = "外部已有的集群参数组名称（与 parameter_group_parameters 互斥，后者优先）"
  type        = string
  default     = null
}

variable "parameter_group_family" {
  description = "集群参数组族（如 docdb8.0 / docdb5.0）；省略时由 engine_version 推导"
  type        = string
  default     = null
}

variable "parameter_group_parameters" {
  description = "自定义集群参数 map（如 { tls = \"enabled\" }）；非空时创建独立参数组"
  type        = map(string)
  default     = {}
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
  description = "DocumentDB 子网组使用的私有子网 ID 列表（至少 2 个不同可用区）"
  type        = list(string)

  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "subnet_ids 至少需要 2 个不同可用区的子网。"
  }
}

variable "vpc_security_group_ids" {
  description = "额外附加到集群的安全组 ID 列表"
  type        = list(string)
  default     = []
}

variable "allowed_cidr_blocks" {
  description = "除 VPC 网段外额外放行的来源 CIDR 列表（如 10.3.0.0/16）"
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
