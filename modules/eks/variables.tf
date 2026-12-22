# Environment
variable "env" {
  description = "环境名称，用于标签与节点组 label"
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

# Public subnet AZ1
variable "public_subnet_az1_id" {
  description = "AZ1 公共子网 ID"
  type        = string
}

# Public subnet AZ2
variable "public_subnet_az2_id" {
  description = "AZ2 公共子网 ID"
  type        = string
}

# Private subnet AZ1（Worker 节点部署子网，无公网 IP，经 NAT 出网）
variable "private_subnet_az1_id" {
  description = "AZ1 私有子网 ID（Worker 节点部署子网，无公网 IP）"
  type        = string
}

# Private subnet AZ2（Worker 节点部署子网，无公网 IP，经 NAT 出网）
variable "private_subnet_az2_id" {
  description = "AZ2 私有子网 ID（Worker 节点部署子网，无公网 IP）"
  type        = string
}

# Security Group
variable "eks_security_group_id" {
  description = "EKS Worker Node Security Group ID"
  type        = string
}

# Master ARN
variable "master_arn" {
  description = "EKS 控制平面 IAM Role ARN"
  type        = string
}

# Worker ARN
variable "worker_arn" {
  description = "Worker Node IAM Role ARN"
  type        = string
}

# Cluster Version
variable "cluster_version" {
  description = "EKS 控制平面 Kubernetes 版本"
  type        = string
}

# 节点 AMI 使用的 Kubernetes 版本（分阶段升级控制）
variable "node_ami_version" {
  description = "节点 AMI 使用的 Kubernetes 版本；null 时跟随 cluster_version。分阶段升级时可先固定为旧版本，只升级控制平面/Addon，再更新为新版本滚动节点。"
  type        = string
  default     = null
  nullable    = true
}

# VPC CNI Version
variable "vpc_cni_version" {
  description = "VPC CNI addon 版本；null 时自动解析与 cluster_version 兼容的最新版本"
  type        = string
  default     = null
  nullable    = true
}

# Kube Proxy Version
variable "kube_proxy_version" {
  description = "kube-proxy addon 版本；null 时自动解析与 cluster_version 兼容的最新版本"
  type        = string
  default     = null
  nullable    = true
}

# CoreDNS Version
variable "coredns_version" {
  description = "CoreDNS addon 版本；null 时自动解析与 cluster_version 兼容的最新版本"
  type        = string
  default     = null
  nullable    = true
}

# 额外托管 Addon
variable "extra_addons" {
  description = "额外 Addon 定义 Map（addon_name => { version, service_account_role_arn }）；version 省略或 null 时自动解析与 cluster_version 兼容的最新版本；aws-ebs-csi-driver 未指定 service_account_role_arn 时由模块自动创建并绑定专用 IRSA Role（AmazonEBSCSIDriverPolicy）"
  type = map(object({
    version                  = optional(string)
    service_account_role_arn = optional(string)
  }))
  default = {}
}

# 控制平面日志类型
variable "cluster_log_types" {
  description = "启用的 EKS 控制平面日志类型"
  type        = list(string)
  default     = ["api", "audit", "authenticator"]
}

# KMS Key ARN（可选）
variable "kms_key_arn" {
  description = "用于加密 Kubernetes secrets 的 KMS Key ARN；为空时不启用"
  type        = string
  default     = null
  nullable    = true
}

# 私有 API Endpoint
variable "endpoint_private_access" {
  description = "是否启用 EKS 私有 API Endpoint"
  type        = bool
  default     = true
}

# 公有 API Endpoint
variable "endpoint_public_access" {
  description = "是否启用 EKS 公有 API Endpoint"
  type        = bool
  default     = true
}

# 公有 API Endpoint 允许的 CIDR
variable "endpoint_public_access_cidrs" {
  description = "允许访问 EKS 公有 API Endpoint 的 CIDR 列表"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# 托管节点组定义 Map
variable "node_groups" {
  description = "托管节点组定义 Map，key 为节点组标识；支持多节点组、Spot、labels 与 taints"
  type = map(object({
    instance_size        = optional(string, "t3.medium")
    desired_size         = optional(number, 3)
    min_size             = optional(number, 1)
    max_size             = optional(number, 7)
    volume_size          = optional(number, 20)
    max_unavailable      = optional(number, 1)
    ami_id               = optional(string)
    capacity_type        = optional(string, "ON_DEMAND")
    labels               = optional(map(string), {})
    launch_template_name = optional(string)
    node_group_name      = optional(string)
    taints = optional(list(object({
      key    = string
      value  = optional(string)
      effect = string
    })), [])
  }))
  default = { default = {} }
}

# 集群管理 IAM Role（可选）
variable "admin_role_name" {
  description = "集群管理 IAM Role 名称；null 时不创建（root 身份无法直接映射 EKS Access Entry）"
  type        = string
  default     = null
  nullable    = true
}

# 允许 AssumeRole 到集群管理 Role 的 principal 列表
variable "admin_assume_role_principals" {
  description = "允许 AssumeRole 到集群管理 Role 的 IAM principal ARN 列表（root / role/xxx / user/xxx）；为空时默认当前账号 root"
  type        = list(string)
  default     = []
}

# 集群管理接入 IAM User（可选）
variable "admin_user_name" {
  description = "集群管理接入 IAM User 名称（仅允许 AssumeRole 到集群管理 Role 与 eks:DescribeCluster）；null 时不创建（已设置 admin_role_name 为前提）"
  type        = string
  default     = null
  nullable    = true
}
