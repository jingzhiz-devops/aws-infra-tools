variable "role_name" {
  description = "IRSA IAM Role 名称"
  type        = string
}

variable "oidc_provider_arn" {
  description = "EKS 集群 OIDC Provider ARN"
  type        = string
}

variable "oidc_issuer_url" {
  description = "EKS 集群 OIDC Issuer URL（例如 https://oidc.eks.us-west-2.amazonaws.com/id/xxxx）"
  type        = string
}

variable "namespace" {
  description = "ServiceAccount 所在 Namespace"
  type        = string
}

variable "service_account_name" {
  description = "需要绑定 IAM Role 的 ServiceAccount 名称"
  type        = string
}

variable "policy_arns" {
  description = "附加到该 Role 的 IAM Policy ARN 列表"
  type        = list(string)
  default     = []
}

variable "inline_policy_json" {
  description = "附加到该 Role 的内联 IAM Policy JSON（如 Teleport / Bytebase 的专属权限）；省略不创建"
  type        = string
  default     = null

  validation {
    condition     = var.inline_policy_json == null || can(jsondecode(var.inline_policy_json))
    error_message = "inline_policy_json 必须为合法的 JSON 字符串。"
  }
}

variable "common_tags" {
  description = "通用标签（Env / Type / Cluster 等），合并到 Role 标签"
  type        = map(string)
  default     = {}
}
