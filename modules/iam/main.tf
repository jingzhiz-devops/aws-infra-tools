locals {
  # 未显式指定名称时按 cluster_name 派生；IAM Role 名称上限 64，Policy / Instance Profile 上限 128
  master_role_name             = coalesce(var.master_role_name, substr("${var.cluster_name}-EKS-Master", 0, 64))
  worker_role_name             = coalesce(var.worker_role_name, substr("${var.cluster_name}-ed-eks-worker", 0, 64))
  worker_instance_profile_name = coalesce(var.worker_instance_profile_name, substr("${var.cluster_name}-EKS-worker-nodes-profile", 0, 128))
  autoscaler_policy_name       = coalesce(var.autoscaler_policy_name, substr("${var.cluster_name}-ed-eks-autoscaler-policy", 0, 128))

  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }
}

# EKS 控制平面 IAM Role
resource "aws_iam_role" "master" {
  name = local.master_role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "eks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = local.master_role_name
  })
}

# EKS 控制平面所需的最小权限策略
moved {
  from = aws_iam_role_policy_attachment.AmazonEKSClusterPolicy
  to   = aws_iam_role_policy_attachment.cluster_policy
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.master.name
}

# Worker Node IAM Role
resource "aws_iam_role" "worker" {
  name = local.worker_role_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = local.worker_role_name
  })
}

# Cluster Autoscaler 专用策略（通过 IRSA 绑定到 ServiceAccount，不再挂到节点角色）
resource "aws_iam_policy" "autoscaler" {
  name = local.autoscaler_policy_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "autoscaling:DescribeAutoScalingGroups",
          "autoscaling:DescribeAutoScalingInstances",
          "autoscaling:DescribeTags",
          "autoscaling:DescribeLaunchConfigurations",
          "autoscaling:SetDesiredCapacity",
          "autoscaling:TerminateInstanceInAutoScalingGroup",
          "ec2:DescribeLaunchTemplateVersions"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = local.autoscaler_policy_name
  })
}

# Worker Node 必需策略：节点注册与网络
moved {
  from = aws_iam_role_policy_attachment.AmazonEKSWorkerNodePolicy
  to   = aws_iam_role_policy_attachment.worker_node_policy
}

resource "aws_iam_role_policy_attachment" "worker_node_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.worker.name
}

# Worker Node 必需策略：VPC CNI
moved {
  from = aws_iam_role_policy_attachment.AmazonEKS_CNI_Policy
  to   = aws_iam_role_policy_attachment.cni_policy
}

resource "aws_iam_role_policy_attachment" "cni_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.worker.name
}

# Worker Node 必需策略：只读拉取 ECR 镜像
moved {
  from = aws_iam_role_policy_attachment.AmazonEC2ContainerRegistryReadOnly
  to   = aws_iam_role_policy_attachment.ecr_read_only
}

resource "aws_iam_role_policy_attachment" "ecr_read_only" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.worker.name
}

# 可选：SSM Session Manager 运维登录节点（如不需要可移除）
moved {
  from = aws_iam_role_policy_attachment.AmazonSSMManagedInstanceCore
  to   = aws_iam_role_policy_attachment.ssm_core
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  role       = aws_iam_role.worker.name
}

# Worker Node Instance Profile
resource "aws_iam_instance_profile" "worker" {
  name = local.worker_instance_profile_name
  role = aws_iam_role.worker.name

  tags = merge(local.common_tags, {
    Name = local.worker_instance_profile_name
  })
}
