# VPC ID
variable "vpc_id" {
  description = "Security Group 所属 VPC ID"
  type        = string
}

# VPC CIDR
variable "vpc_cidr" {
  description = "VPC CIDR 网段，用于限制入站来源"
  type        = string
}

# Environment
variable "env" {
  description = "环境名称，用于资源标签"
  type        = string
}

# Type
variable "type" {
  description = "环境类型，用于资源标签"
  type        = string
}

# Stack name
variable "cluster_name" {
  description = "EKS 集群名称"
  type        = string
}

# Security Group name（默认值与已有基础设施保持一致，避免触发替换）
variable "security_group_name" {
  description = "Worker Node Security Group 名称"
  type        = string
  default     = "Worker node security group"
}
