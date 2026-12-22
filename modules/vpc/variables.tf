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

# VPC CIDR
variable "vpc_cidr" {
  description = "VPC CIDR 网段"
  type        = string
  default     = "10.0.0.0/16"
}

# CIDR of public subnet in AZ1
variable "public_subnet_az1_cidr" {
  description = "AZ1 公共子网 CIDR"
  type        = string
  default     = "10.0.1.0/24"
}

# CIDR of public subnet in AZ2
variable "public_subnet_az2_cidr" {
  description = "AZ2 公共子网 CIDR"
  type        = string
  default     = "10.0.2.0/24"
}

# CIDR of private subnet in AZ1（Worker 节点 / RDS DB Subnet Group 等使用）
variable "private_subnet_az1_cidr" {
  description = "AZ1 私有子网 CIDR"
  type        = string
  default     = "10.0.32.0/19"
}

# CIDR of private subnet in AZ2
variable "private_subnet_az2_cidr" {
  description = "AZ2 私有子网 CIDR"
  type        = string
  default     = "10.0.64.0/19"
}
