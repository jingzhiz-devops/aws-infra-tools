# ElastiCache 复制组标识符（区域唯一，1-40 位字母/数字/连字符，以字母开头）
variable "identifier" {
  description = "ElastiCache 复制组标识符，如 redis-prod-usw2-saas"
  type        = string

  validation {
    condition     = length(var.identifier) <= 40 && can(regex("^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)*$", var.identifier))
    error_message = "identifier 必须为 1-40 位字母/数字/连字符，以字母开头、不以连字符结尾且不含连续连字符。"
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

variable "engine" {
  description = "引擎类型：valkey 或 redis（默认 valkey，与 tmk-infra 一致）"
  type        = string
  default     = "valkey"

  validation {
    condition     = contains(["valkey", "redis"], var.engine)
    error_message = "engine 仅支持 valkey 或 redis。"
  }
}

variable "engine_version" {
  description = "引擎版本，如 \"8.0\"；省略使用 AWS 默认版本"
  type        = string
  default     = "8.0"
}

variable "node_type" {
  description = "节点规格，如 cache.t4g.small（Graviton）"
  type        = string
  default     = "cache.t4g.small"
}

variable "num_cache_clusters" {
  description = "集群节点数量（1-6，默认 2 便于开启自动故障转移 / Multi-AZ）"
  type        = number
  default     = 2

  validation {
    condition     = var.num_cache_clusters >= 1 && var.num_cache_clusters <= 6
    error_message = "num_cache_clusters 取值需在 1-6 之间。"
  }
}

variable "port" {
  description = "监听端口（默认 6379）"
  type        = number
  default     = 6379

  validation {
    condition     = var.port >= 1 && var.port <= 65535
    error_message = "port 取值需在 1-65535 之间。"
  }
}

variable "transit_encryption_enabled" {
  description = "是否开启传输加密（TLS）。开启后自动生成 Auth Token 并写入 Secrets Manager"
  type        = bool
  default     = false
}

variable "at_rest_encryption_enabled" {
  description = "是否开启静态加密；省略时默认与 transit_encryption_enabled 一致（与 tmk-infra 一致）"
  type        = bool
  default     = null
}

variable "automatic_failover_enabled" {
  description = "是否开启自动故障转移（默认 true；num_cache_clusters < 2 时必须为 false）"
  type        = bool
  default     = true
}

variable "multi_az_enabled" {
  description = "是否开启 Multi-AZ（默认 true；需同时开启 automatic_failover_enabled）"
  type        = bool
  default     = true
}

variable "kms_key_id" {
  description = "静态加密 KMS Key ID；省略使用 AWS 托管密钥（需 at_rest_encryption_enabled = true）"
  type        = string
  default     = null
}

variable "auto_minor_version_upgrade" {
  description = "是否自动小版本升级（默认 true，与 tmk-infra 一致）"
  type        = bool
  default     = true
}

variable "apply_immediately" {
  description = "是否立即应用变更（默认 false，在维护窗口应用）"
  type        = bool
  default     = false
}

variable "maintenance_window" {
  description = "维护窗口（UTC），如 \"sun:05:00-sun:06:00\""
  type        = string
  default     = null
}

variable "snapshot_retention_limit" {
  description = "自动快照保留天数（0-35）；省略不设置"
  type        = number
  default     = null

  validation {
    condition     = var.snapshot_retention_limit == null || (var.snapshot_retention_limit >= 0 && var.snapshot_retention_limit <= 35)
    error_message = "snapshot_retention_limit 取值需在 0-35 之间，或省略。"
  }
}

variable "snapshot_window" {
  description = "快照窗口（UTC），如 \"03:00-04:00\""
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "所属 VPC ID"
  type        = string
}

variable "vpc_cidr" {
  description = "所属 VPC CIDR（默认放行其访问缓存端口）"
  type        = string
}

variable "subnet_ids" {
  description = "ElastiCache 子网组使用的私有子网 ID 列表（至少 2 个不同可用区）"
  type        = list(string)

  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "subnet_ids 至少需要 2 个不同可用区的子网。"
  }
}

variable "vpc_security_group_ids" {
  description = "额外附加到复制组的安全组 ID 列表"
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
