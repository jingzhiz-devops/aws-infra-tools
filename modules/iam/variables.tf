variable "cluster_name" {
  description = "EKS 集群名称"
  type        = string
}

variable "env" {
  description = "环境名称，用于资源标签"
  type        = string
}

variable "type" {
  description = "环境类型，用于资源标签"
  type        = string
}

# 以下命名变量均可显式指定（用于兼容既有资源或自定义命名）；
# 留空（null）时按 cluster_name 派生，避免同账号多集群命名冲突。

variable "master_role_name" {
  description = "EKS 控制平面 IAM Role 名称；null 时使用 {cluster_name}-EKS-Master"
  type        = string
  default     = null
  nullable    = true
}

variable "worker_role_name" {
  description = "Worker Node IAM Role 名称；null 时使用 {cluster_name}-ed-eks-worker"
  type        = string
  default     = null
  nullable    = true
}

variable "worker_instance_profile_name" {
  description = "Worker Node IAM Instance Profile 名称；null 时使用 {cluster_name}-EKS-worker-nodes-profile"
  type        = string
  default     = null
  nullable    = true
}

variable "autoscaler_policy_name" {
  description = "Cluster Autoscaler IAM Policy 名称；null 时使用 {cluster_name}-ed-eks-autoscaler-policy"
  type        = string
  default     = null
  nullable    = true
}
