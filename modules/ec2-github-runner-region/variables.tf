variable "region" {
  description = "该实例部署的 AWS Region（实际调用的 Provider 别名在根模块 providers 中传入）"
  type        = string
}

variable "tag_prefix" {
  description = "资源标签 ManagedBy 的值，同时用于资源命名前缀"
  type        = string
  default     = "ec2-github-runner"
}

variable "vpc_cidr" {
  description = "该区域专属 VPC CIDR（默认 10.255.<index>.0/24，由根模块按区域索引推导）"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr 必须为合法的 IPv4 CIDR（如 10.255.0.0/24）。"
  }
}

variable "subnet_cidr" {
  description = "VPC 内公共子网 CIDR（默认取 vpc_cidr 的第一个 /26，如 10.255.0.0/26）"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.subnet_cidr))
    error_message = "subnet_cidr 必须为合法的 IPv4 CIDR（如 10.255.0.0/26）。"
  }
}

variable "tags" {
  description = "附加资源标签"
  type        = map(string)
  default     = {}
}
