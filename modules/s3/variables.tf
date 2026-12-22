# 存储桶逻辑标识（用于标签；bucket_name 为空时用于派生桶名）
variable "name" {
  description = "存储桶逻辑标识（建议小写字母/数字/-）"
  type        = string
}

# S3 bucket 实际名称（全局唯一，小写 3-63 字符）；为空时自动生成 <name>-<account_id>
variable "bucket_name" {
  description = "S3 bucket 名称；为空时自动生成 <name>-<account_id>"
  type        = string
  default     = null
}

# Environment
variable "env" {
  description = "环境名称，用于资源标签"
  type        = string
  default     = "Shared"
}

# Type
variable "type" {
  description = "环境类型，用于资源标签"
  type        = string
  default     = "Shared"
}

# 关联集群名称（共享桶可保持默认）
variable "cluster_name" {
  description = "所属 EKS 集群名称，用于资源标签"
  type        = string
  default     = "shared"
}

variable "versioning_enabled" {
  description = "是否开启版本控制"
  type        = bool
  default     = true
}

variable "force_destroy" {
  description = "删除 bucket 时是否强制删除其中对象（生产建议保持 false）"
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "SSE-KMS 密钥 ARN；为空时使用 SSE-S3（AES256）"
  type        = string
  default     = null
}

variable "block_public_access" {
  description = "是否启用 S3 Block Public Access（强烈建议保持 true）"
  type        = bool
  default     = true
}

variable "lifecycle_rules" {
  description = "生命周期规则列表；为空时不创建生命周期配置"
  type = list(object({
    id                                     = string
    enabled                                = optional(bool, true)
    prefix                                 = optional(string, "")
    expiration_days                        = optional(number)
    noncurrent_expiration_days             = optional(number)
    abort_incomplete_multipart_upload_days = optional(number)
  }))
  default = []
}

variable "tags" {
  description = "附加资源标签"
  type        = map(string)
  default     = {}
}
