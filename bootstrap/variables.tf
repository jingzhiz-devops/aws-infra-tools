variable "region" {
  description = "Terraform state 桶所在区域（new AWS experience 项目为单区域）"
  type        = string
  default     = "us-east-1"
}

variable "bucket_name" {
  description = "Terraform state 桶名称（全局唯一，不能包含大写字母）"
  type        = string
  default     = "aws-infra-tools-tfstate-632054408870"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name 必须为合法的 S3 桶名（3-63 位小写字母/数字/点/连字符）。"
  }
}

variable "tags" {
  description = "state 桶通用标签"
  type        = map(string)
  default = {
    Project = "aws-infra-tools"
    Purpose = "terraform-state"
  }
}
