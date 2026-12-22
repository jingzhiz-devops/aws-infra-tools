locals {
  common_tags = {
    Env     = var.env
    Type    = var.type
    Cluster = var.cluster_name
  }

  # 节点 AMI 使用的 Kubernetes 版本：分阶段升级时可固定为旧版本，先升级控制平面/Addon，再滚动节点
  node_ami_kubernetes_version = coalesce(var.node_ami_version, var.cluster_version)

  # 仅当存在未指定自定义 AMI 的节点组时才查询 SSM（避免无意义的外部数据源依赖）
  need_ssm_ami = anytrue([for ng in values(var.node_groups) : ng.ami_id == null])

  # 核心 Addon + 额外 Addon（同名时 extra_addons 覆盖核心配置）
  # 统一为 { version, service_account_role_arn } 结构，便于向 aws_eks_addon 透传 IRSA Role
  addons = merge(
    {
      "vpc-cni"    = { version = var.vpc_cni_version, service_account_role_arn = null }
      "kube-proxy" = { version = var.kube_proxy_version, service_account_role_arn = null }
      "coredns"    = { version = var.coredns_version, service_account_role_arn = null }
    },
    {
      for name, cfg in var.extra_addons : name => {
        version                  = cfg.version
        service_account_role_arn = cfg.service_account_role_arn
      }
    }
  )

  # aws-ebs-csi-driver 专用 IRSA：启用 Addon 且未显式指定 service_account_role_arn 时，
  # 由模块自动创建 IRSA Role（绑定 AmazonEBSCSIDriverPolicy），无需额外 platform_irsa 接线
  ebs_csi_addon       = try(var.extra_addons["aws-ebs-csi-driver"], null)
  create_ebs_csi_irsa = local.ebs_csi_addon != null && local.ebs_csi_addon.service_account_role_arn == null

  # Addon 实际使用的 service_account_role_arn：aws-ebs-csi-driver 未显式指定时使用模块自动创建的 IRSA Role
  addon_service_account_role_arns = {
    for name, cfg in local.addons : name => (
      name == "aws-ebs-csi-driver" && local.create_ebs_csi_irsa
      ? one(aws_iam_role.ebs_csi[*].arn)
      : cfg.service_account_role_arn
    )
  }

  # version 为 null 的 Addon 自动解析与 cluster_version 兼容的最新版本
  auto_version_addons = { for name, cfg in local.addons : name => cfg if cfg.version == null }

  # 允许 AssumeRole 到集群管理 Role 的 IAM principal；未显式指定时默认为当前账号 root
  admin_assume_role_principals = length(var.admin_assume_role_principals) > 0 ? var.admin_assume_role_principals : [
    "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"
  ]
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

data "aws_ssm_parameter" "eks_ami" {
  count = local.need_ssm_ami ? 1 : 0
  name  = "/aws/service/eks/optimized-ami/${local.node_ami_kubernetes_version}/amazon-linux-2023/x86_64/standard/recommended/image_id"
}

# 自动解析 Addon 最新兼容版本（仅针对未显式指定版本的 Addon）
data "aws_eks_addon_version" "auto" {
  for_each = local.auto_version_addons

  addon_name         = each.key
  kubernetes_version = var.cluster_version
  most_recent        = true
}

# EKS 控制平面
resource "aws_eks_cluster" "eks" {
  name     = var.cluster_name
  role_arn = var.master_arn
  version  = var.cluster_version

  enabled_cluster_log_types = var.cluster_log_types

  access_config {
    authentication_mode = "API_AND_CONFIG_MAP"
  }

  vpc_config {
    subnet_ids              = [var.public_subnet_az1_id, var.public_subnet_az2_id]
    endpoint_private_access = var.endpoint_private_access
    endpoint_public_access  = var.endpoint_public_access
    public_access_cidrs     = var.endpoint_public_access_cidrs
  }

  dynamic "encryption_config" {
    for_each = var.kms_key_arn == null ? [] : [var.kms_key_arn]
    content {
      provider {
        key_arn = encryption_config.value
      }
      resources = ["secrets"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-eks"
  })

  timeouts {
    create = "30m"
    update = "60m"
    delete = "30m"
  }
}

# EKS 自动创建的集群安全组默认只允许自引用入站；显式放行 Worker Node 访问 API Server（443）
resource "aws_vpc_security_group_ingress_rule" "cluster_from_nodes_https" {
  security_group_id            = aws_eks_cluster.eks.vpc_config[0].cluster_security_group_id
  description                  = "Allow Kubernetes API (HTTPS) from worker nodes"
  referenced_security_group_id = var.eks_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-cluster-api-from-nodes"
  })
}

# 集群管理访问（可选）：IAM Role + EKS Access Entry + AmazonEKSClusterAdminPolicy
# root 身份不能直接作为 EKS Access Entry 的 principal，且 root 不能 AssumeRole，
# kubectl 需通过专用 IAM User（admin_user_name）AssumeRole 到该 Role
locals {
  create_cluster_admin      = var.admin_role_name == null ? 0 : 1
  create_cluster_admin_user = var.admin_user_name == null ? 0 : 1
}

data "aws_iam_policy_document" "cluster_admin_assume_role" {
  count = local.create_cluster_admin

  statement {
    sid     = "AllowAssumeRoleForEksAdmin"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = local.admin_assume_role_principals
    }
  }
}

resource "aws_iam_role" "cluster_admin" {
  count = local.create_cluster_admin

  name               = var.admin_role_name
  assume_role_policy = data.aws_iam_policy_document.cluster_admin_assume_role[0].json

  tags = merge(local.common_tags, {
    Name = var.admin_role_name
  })
}

resource "aws_eks_access_entry" "cluster_admin" {
  count = local.create_cluster_admin

  cluster_name  = aws_eks_cluster.eks.name
  principal_arn = aws_iam_role.cluster_admin[0].arn
  type          = "STANDARD"

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-cluster-admin"
  })
}

resource "aws_eks_access_policy_association" "cluster_admin" {
  count = local.create_cluster_admin

  cluster_name  = aws_eks_cluster.eks.name
  principal_arn = aws_iam_role.cluster_admin[0].arn
  policy_arn    = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.cluster_admin]
}

# 接入用 IAM User：仅允许 AssumeRole 到集群管理 Role 与 eks:DescribeCluster，
# 用于生成 kubeconfig（root 无法 AssumeRole，长期凭证请保存在本地或 Secrets Manager，勿提交仓库）
data "aws_iam_policy_document" "cluster_admin_user" {
  count = local.create_cluster_admin_user

  statement {
    sid       = "AssumeClusterAdminRole"
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = [aws_iam_role.cluster_admin[0].arn]
  }

  statement {
    sid       = "DescribeEksCluster"
    effect    = "Allow"
    actions   = ["eks:DescribeCluster"]
    resources = [aws_eks_cluster.eks.arn]
  }
}

resource "aws_iam_user" "cluster_admin" {
  count = local.create_cluster_admin_user

  name = var.admin_user_name

  tags = merge(local.common_tags, {
    Name = var.admin_user_name
  })
}

resource "aws_iam_user_policy" "cluster_admin" {
  count = local.create_cluster_admin_user

  name   = substr("${var.cluster_name}-cluster-admin-access", 0, 128)
  user   = aws_iam_user.cluster_admin[0].name
  policy = data.aws_iam_policy_document.cluster_admin_user[0].json
}

resource "aws_iam_access_key" "cluster_admin" {
  count = local.create_cluster_admin_user

  user = aws_iam_user.cluster_admin[0].name

  depends_on = [aws_iam_user_policy.cluster_admin]
}

# EKS 集群 OIDC Provider（用于 IRSA）
data "tls_certificate" "eks" {
  url = aws_eks_cluster.eks.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "eks" {
  url             = aws_eks_cluster.eks.identity[0].oidc[0].issuer
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks.certificates[0].sha1_fingerprint]

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-oidc"
  })
}

# aws-ebs-csi-driver 专用 IRSA Role（仅当 extra_addons 启用该 Addon 且未显式指定 service_account_role_arn 时创建）
# controller 以 kube-system/ebs-csi-controller-sa 身份调用 EC2 API 创建/挂载/删除 EBS 卷
data "aws_iam_policy_document" "ebs_csi_assume_role" {
  count = local.create_ebs_csi_irsa ? 1 : 0

  statement {
    sid     = "AllowEbsCsiControllerServiceAccount"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(aws_iam_openid_connect_provider.eks.url, "https://", "")}:sub"
      values   = ["system:serviceaccount:kube-system:ebs-csi-controller-sa"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(aws_iam_openid_connect_provider.eks.url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  count = local.create_ebs_csi_irsa ? 1 : 0

  name               = substr("${var.cluster_name}-ebs-csi-driver", 0, 64)
  assume_role_policy = data.aws_iam_policy_document.ebs_csi_assume_role[0].json

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-ebs-csi-driver"
  })
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  count = local.create_ebs_csi_irsa ? 1 : 0

  role       = aws_iam_role.ebs_csi[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# Worker Node Launch Template（按节点组 for_each）
moved {
  from = aws_launch_template.worker-node-launch-template
  to   = aws_launch_template.worker
}

moved {
  from = aws_launch_template.worker
  to   = aws_launch_template.this["default"]
}

resource "aws_launch_template" "this" {
  for_each = var.node_groups

  name                   = coalesce(each.value.launch_template_name, substr("${var.cluster_name}-${each.key}-lt", 0, 128))
  image_id               = each.value.ami_id != null ? each.value.ami_id : data.aws_ssm_parameter.eks_ami[0].value
  instance_type          = each.value.instance_size
  update_default_version = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = each.value.volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  vpc_security_group_ids = [var.eks_security_group_id]

  # AL2023 节点使用 nodeadm NodeConfig 初始化；自定义 Launch Template 需显式传入集群元数据
  user_data = base64encode(templatefile("${path.module}/user_data.tpl", {
    cluster_name     = var.cluster_name
    cluster_endpoint = aws_eks_cluster.eks.endpoint
    cluster_ca       = aws_eks_cluster.eks.certificate_authority[0].data
    service_cidr     = aws_eks_cluster.eks.kubernetes_network_config[0].service_ipv4_cidr
  }))

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.cluster_name}-worker-node"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name = "${var.cluster_name}-worker-node-volume"
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-${each.key}-worker-launch-template"
  })
}

# EKS 托管节点组（按节点组 for_each）
moved {
  from = aws_eks_node_group.node-grp
  to   = aws_eks_node_group.worker
}

moved {
  from = aws_eks_node_group.worker
  to   = aws_eks_node_group.this["default"]
}

resource "aws_eks_node_group" "this" {
  for_each = var.node_groups

  cluster_name    = aws_eks_cluster.eks.name
  node_group_name = coalesce(each.value.node_group_name, substr("${var.cluster_name}-${each.key}", 0, 63))
  node_role_arn   = var.worker_arn
  # Worker 节点部署在私有子网（无公网 IP，减少暴露面）：与控制平面通信走 VPC 内网私有 Endpoint，出网经 NAT Gateway
  subnet_ids = [var.private_subnet_az1_id, var.private_subnet_az2_id]

  capacity_type = each.value.capacity_type

  launch_template {
    name    = aws_launch_template.this[each.key].name
    version = tostring(aws_launch_template.this[each.key].latest_version)
  }

  labels = merge({ env = var.env }, each.value.labels)

  scaling_config {
    desired_size = each.value.desired_size
    max_size     = each.value.max_size
    min_size     = each.value.min_size
  }

  update_config {
    max_unavailable = each.value.max_unavailable
  }

  dynamic "taint" {
    for_each = each.value.taints
    content {
      key    = taint.value.key
      value  = taint.value.value
      effect = taint.value.effect
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-${each.key}-worker-node-group"
  })
}

# EKS 托管 Addon
moved {
  from = aws_eks_addon.example
  to   = aws_eks_addon.this
}

resource "aws_eks_addon" "this" {
  for_each = local.addons

  cluster_name                = aws_eks_cluster.eks.name
  addon_name                  = each.key
  addon_version               = each.value.version != null ? each.value.version : data.aws_eks_addon_version.auto[each.key].version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  # aws-ebs-csi-driver 未显式指定时由模块自动创建的 IRSA Role 注入，EKS 会为 controller SA 打 role-arn 注解
  service_account_role_arn = local.addon_service_account_role_arns[each.key]

  tags = merge(local.common_tags, {
    Name = "${var.cluster_name}-${each.key}"
  })
}
