variable "user_name" {
  description = "GitHub Actions Runner 使用的 IAM 用户名"
  type        = string
  default     = "ec2-github-runner"
}

variable "user_path" {
  description = "IAM 用户与 Policy 的路径（参考 tmk-infra 的 /system/ec2-github-runner/）"
  type        = string
  default     = "/system/ec2-github-runner/"
}

variable "policy_name" {
  description = "IAM Policy 名称"
  type        = string
  default     = "ec2-github-runner-policy"
}

variable "tag_prefix" {
  description = "资源标签 ManagedBy 的值，同时用于约束 RunInstances / TerminateInstances 权限"
  type        = string
  default     = "ec2-github-runner"
}

variable "allowed_instance_types" {
  description = "RunInstances 允许创建的 EC2 实例类型通配符列表"
  type        = list(string)
  default = [
    "t3.*",
    "t3a.*",
    "t4g.*",
    "m5.*",
    "m5a.*",
    "m6g.*",
    "c5.*",
    "c5a.*",
    "c6g.*",
  ]

  validation {
    condition     = length(var.allowed_instance_types) > 0
    error_message = "allowed_instance_types 不能为空。"
  }
}

variable "allowed_regions" {
  description = "IAM Policy aws:RequestedRegion 允许的区域列表（通常与根模块 ec2_github_runner.regions 的 key 一致）"
  type        = list(string)

  validation {
    condition     = length(var.allowed_regions) > 0
    error_message = "allowed_regions 不能为空。"
  }
}

variable "tags" {
  description = "附加资源标签"
  type        = map(string)
  default     = {}
}
