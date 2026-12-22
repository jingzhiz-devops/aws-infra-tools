locals {
  # OIDC issuer URL 去掉 https:// 后作为 Condition Key 的前缀
  oidc_issuer = replace(var.oidc_issuer_url, "https://", "")
}

# 通过 EKS OIDC Provider 为指定 Kubernetes ServiceAccount 创建 IRSA Role
resource "aws_iam_role" "this" {
  name = var.role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = var.oidc_provider_arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_issuer}:sub" = "system:serviceaccount:${var.namespace}:${var.service_account_name}"
            "${local.oidc_issuer}:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(var.common_tags, {
    Name = var.role_name
  })
}

resource "aws_iam_role_policy_attachment" "this" {
  # 用列表下标作为 key：新建集群首次 plan 时 policy_arns 里的 ARN（如 autoscaler policy）
  # 依赖 apply 后才产生的资源属性，直接把 ARN 当 key 会触发 Invalid for_each argument
  for_each = { for idx, arn in var.policy_arns : tostring(idx) => arn }

  role       = aws_iam_role.this.name
  policy_arn = each.value
}

# 内联 Policy（用于 Teleport / Bytebase 等平台组件的最小权限策略）
resource "aws_iam_role_policy" "inline" {
  count = var.inline_policy_json == null ? 0 : 1

  name   = "${var.role_name}-inline"
  role   = aws_iam_role.this.id
  policy = var.inline_policy_json
}
