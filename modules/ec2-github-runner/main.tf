locals {
  # 与 tmk-infra 一致：ManagedBy 固定为 tag_prefix（Runner 启动实例时会带上同名标签），
  # 便于 IAM 条件 ec2:ResourceTag/ManagedBy 精确限定可终止的实例范围
  common_tags = merge({
    Project   = "aws-ec2-github-runner"
    ManagedBy = var.tag_prefix
  }, var.tags)
}

# GitHub Actions 使用的 IAM 用户
resource "aws_iam_user" "this" {
  name = var.user_name
  path = var.user_path

  tags = merge(local.common_tags, {
    Name = var.user_name
  })
}

# 最小权限 Policy：仅允许在指定区域按白名单规格创建带 ManagedBy 标签的实例，
# 以及终止 / 查询 / 创建时打标（语句结构与 tmk-infra pkg/aws/ec2-github-runner/iam.go 保持一致）
resource "aws_iam_policy" "this" {
  name = var.policy_name
  path = var.user_path

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "RunInstancesOnInstance"
        Effect   = "Allow"
        Action   = "ec2:RunInstances"
        Resource = "arn:aws:ec2:*:*:instance/*"
        Condition = {
          StringLike = {
            "ec2:InstanceType" = var.allowed_instance_types
          }
          StringEquals = {
            "aws:RequestTag/ManagedBy" = var.tag_prefix
            "aws:RequestedRegion"      = var.allowed_regions
          }
        }
      },
      {
        Sid    = "RunInstancesOnResources"
        Effect = "Allow"
        Action = "ec2:RunInstances"
        Resource = [
          "arn:aws:ec2:*::image/*",
          "arn:aws:ec2:*:*:network-interface/*",
          "arn:aws:ec2:*:*:subnet/*",
          "arn:aws:ec2:*:*:security-group/*",
          "arn:aws:ec2:*:*:volume/*",
          "arn:aws:ec2:*:*:key-pair/*",
        ]
        Condition = {
          StringEquals = {
            "aws:RequestedRegion" = var.allowed_regions
          }
        }
      },
      {
        Sid      = "TerminateRunnerInstances"
        Effect   = "Allow"
        Action   = "ec2:TerminateInstances"
        Resource = "*"
        Condition = {
          StringEquals = {
            "ec2:ResourceTag/ManagedBy" = var.tag_prefix
          }
        }
      },
      {
        Sid    = "DescribeInstances"
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeInstanceStatus",
          "ec2:GetConsoleOutput",
        ]
        Resource = "*"
      },
      {
        Sid      = "TagOnCreate"
        Effect   = "Allow"
        Action   = "ec2:CreateTags"
        Resource = "*"
        Condition = {
          StringEquals = {
            "ec2:CreateAction" = "RunInstances"
          }
        }
      },
    ]
  })

  tags = merge(local.common_tags, {
    Name = var.policy_name
  })
}

resource "aws_iam_user_policy_attachment" "this" {
  user       = aws_iam_user.this.name
  policy_arn = aws_iam_policy.this.arn
}

# Access Key 会进入 Terraform state（敏感字段）；CI 侧推荐从 Secrets Manager 读取凭证
resource "aws_iam_access_key" "this" {
  user = aws_iam_user.this.name

  depends_on = [aws_iam_user_policy_attachment.this]
}

resource "random_id" "secret_suffix" {
  byte_length = 4
}

# 凭证存入 Secrets Manager：名称 <tag_prefix>/credentials-<hex>，JSON 字段 access_key_id / secret_access_key
resource "aws_secretsmanager_secret" "credentials" {
  name        = "${var.tag_prefix}/credentials-${random_id.secret_suffix.hex}"
  description = "AWS credentials for ec2-github-runner GitHub Action"

  tags = merge(local.common_tags, {
    Name = "${var.tag_prefix}/credentials"
  })
}

resource "aws_secretsmanager_secret_version" "credentials" {
  secret_id = aws_secretsmanager_secret.credentials.id
  secret_string = jsonencode({
    access_key_id     = aws_iam_access_key.this.id
    secret_access_key = aws_iam_access_key.this.secret
  })
}
