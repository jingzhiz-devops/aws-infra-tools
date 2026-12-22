# 生产环境 - 美国东部区域（us-east-1 / N. Virginia）
# 新建集群 + 独立 state（envs/prod/use1/backend.hcl），与 usa / jp / dev 互不影响
region = "us-east-1"

clusters = {
  "prod-use1-cluster" = {
    cluster_name    = "prod-use1-cluster"
    env             = "Prod"
    type            = "Production"
    cluster_version = "1.36"

    # 所有 IAM / Security Group / Launch Template / Node Group 名称均按 cluster_name 自动派生，
    # 不复用 usa 的遗留全局名称（EKS-Master / ed-eks-worker 等），同账号多集群共存不冲突。

    # 锁定 Addon 版本（1.36 兼容版本，便于回滚）；升级 K8s 时同步修改，或删除这几行改为自动解析最新兼容版本
    vpc_cni_version    = "v1.23.2-eksbuild.12"
    kube_proxy_version = "v1.36.0-eksbuild.75"
    coredns_version    = "v1.14.7-eksbuild.35"

    # 额外 Addon（version 省略时自动解析最新兼容版本）：
    # aws-ebs-csi-driver：EBS CSI 驱动（EBS 卷动态供给，gp3 StorageClass 依赖的 provisioner）
    #   - 模块自动创建专用 IRSA Role（prod-use1-cluster-ebs-csi-driver）并绑定 AmazonEBSCSIDriverPolicy
    #   - 配套 gp3 StorageClass 见 k8s/apps/ebs-gp3-storageclass（apply 后执行 make k8s-apply APP=ebs-gp3-storageclass）
    extra_addons = {
      "aws-ebs-csi-driver" = {}
    }

    # 与 usa（10.0.0.0/16）、dev（10.1.0.0/16）、jp（10.2.0.0/16）不重叠的 VPC 网段
    vpc_cidr               = "10.3.0.0/16"
    public_subnet_az1_cidr = "10.3.1.0/24"
    public_subnet_az2_cidr = "10.3.2.0/24"

    node_groups = {
      "default" = {
        # 当前账号为 FREE 计划，仅允许 Free Tier 合格实例类型（t3.medium 等会被拒绝）；
        # c7i-flex.large（2 vCPU / 4 GiB）与 t3.medium 内存一致，升级付费计划后可改回 t3.medium
        instance_size   = "c7i-flex.large"
        desired_size    = 3
        min_size        = 1
        max_size        = 7
        volume_size     = 20
        max_unavailable = 1
      }
    }

    # 集群管理访问（kubectl 登录）：创建 IAM Role + EKS Access Entry（AmazonEKSClusterAdminPolicy），
    # 信任策略默认允许本账号 root AssumeRole；登录时用 --role-arn 该 Role（make kubeconfig 已内置）
    admin_role_name = "prod-use1-cluster-admin"
    # root 账号不能 AssumeRole，额外创建接入用 IAM User（仅可 AssumeRole 到上面的 Role + eks:DescribeCluster），
    # 本地 profile 名为 prod-use1-kubectl（Access Key 见 terraform output cluster_admin_credentials）
    admin_user_name = "prod-use1-kubectl"

    # 关闭 EKS 公有 API Endpoint，仅保留 VPC 内私有 Endpoint；
    # 节点与集群内组件（含 Teleport Auth）走私有 Endpoint，管理操作通过 Teleport 访问
    endpoint_public_access = false
    # 如需临时恢复公有 Endpoint，请同时限制来源 IP，例如：
    # endpoint_public_access       = true
    # endpoint_public_access_cidrs = ["203.0.113.10/32"]
  }
}

# ============================================================================
# 平台组件（use1 专属）：Teleport 会话录制桶 + 平台组件 IRSA Role
# ============================================================================
s3_buckets = {
  # Teleport 会话录制桶（桶名自动生成：teleport-session-recordings-632054408870）
  "teleport-session-recordings" = {
    env                = "Prod"
    type               = "Production"
    cluster_name       = "prod-use1-cluster"
    versioning_enabled = true
  }
}

platform_irsa_roles = {
  # Teleport Auth（teleport/teleport SA）访问 DynamoDB 状态/审计表 + S3 会话录制桶；
  # DynamoDB 表 teleport-cluster-state / teleport-audit-events 由 Teleport 首次启动自动创建
  "teleport" = {
    cluster_key          = "prod-use1-cluster"
    namespace            = "teleport"
    service_account_name = "teleport"
    inline_policy_file   = "envs/prod/use1/policies/teleport-irsa.json"
  }

  # AWS Load Balancer Controller（kube-system/aws-load-balancer-controller），
  # 官方 IAM 策略（Traefik / Teleport 的 NLB 依赖，不启用 LBC 时 LoadBalancer 无法创建 NLB）
  "aws-load-balancer-controller" = {
    cluster_key          = "prod-use1-cluster"
    namespace            = "kube-system"
    service_account_name = "aws-load-balancer-controller"
    inline_policy_file   = "envs/prod/use1/policies/aws-load-balancer-controller-iam-policy.json"
  }
}

# S3 存储桶示例（可选，取消注释即可创建；key 为逻辑标识，bucket_name 留空时自动生成 <key>-<账号ID>）
# s3_buckets = {
#   "prod-use1-data" = {
#     env          = "Prod"
#     type         = "Production"
#     cluster_name = "prod-use1-cluster"
#     versioning_enabled = true
#     lifecycle_rules = [
#       {
#         id                                     = "expire-tmp"
#         prefix                                 = "tmp/"
#         expiration_days                        = 30
#         noncurrent_expiration_days             = 7
#         abort_incomplete_multipart_upload_days = 3
#       }
#     ]
#   }
# }

# RDS 实例示例（可选，取消注释即可创建；部署在所属集群 VPC 的私有子网中，主用户密码由 AWS 托管存入 Secrets Manager）
# rds_instances = {
#   "pg-prod-use1-saas" = {
#     cluster_key          = "prod-use1-cluster"
#     engine               = "postgres"
#     engine_version       = "17.6"
#     instance_class       = "db.m7g.large" # Graviton3 通用型（2c8g）；小规格可用 db.t4g.medium
#     allocated_storage    = 100
#     max_allocated_storage = 500
#     username             = "root"
#     db_name              = "saas"
#     # 生产环境：7 天备份 + Multi-AZ + 删除保护 + 删除前留最终快照
#     backup_retention_period = 7
#     backup_window           = "03:00-04:00"
#     maintenance_window      = "sun:04:00-sun:05:00"
#     multi_az                = true
#     deletion_protection     = true
#     skip_final_snapshot     = false
#   }
# }

# ElastiCache 示例（可选，valkey/redis 兼容；生产建议 2 节点 + 自动故障转移 + Multi-AZ + 快照）
# elasticache_clusters = {
#   "valkey-prod-use1-saas" = {
#     cluster_key                = "prod-use1-cluster"
#     engine                     = "valkey"
#     engine_version             = "8.0"
#     node_type                  = "cache.m7g.large" # 小规格可用 cache.t4g.small
#     num_cache_clusters         = 2
#     port                       = 6379
#     # 默认不启用 TLS，依赖 VPC 安全组隔离（开启 TLS 会自动生成 auth_token 并存入 Secrets Manager）
#     transit_encryption_enabled = false
#     at_rest_encryption_enabled = true
#     automatic_failover_enabled = true
#     multi_az_enabled           = true
#     maintenance_window         = "sun:05:00-sun:06:00"
#     snapshot_retention_limit   = 7
#     snapshot_window            = "03:00-04:00"
#     auto_minor_version_upgrade = true
#   }
# }

# DocumentDB 示例（可选，MongoDB 兼容；主用户密码由 AWS 托管存入 Secrets Manager）
# 注意：new AWS experience 下 DocumentDB 属于 Paid Plan 服务，FREE 计划调用会被 SCP 拒绝
# docdb_clusters = {
#   "docdb-prod-use1-saas" = {
#     cluster_key                  = "prod-use1-cluster"
#     engine_version               = "8.0.0"
#     master_username              = "root"
#     instance_class               = "db.t4g.medium"
#     instance_count               = 2
#     port                         = 27017
#     backup_retention_period      = 7
#     preferred_backup_window      = "03:00-04:00"
#     preferred_maintenance_window = "sun:04:00-sun:05:00"
#     deletion_protection          = true
#     skip_final_snapshot          = false
#     storage_encrypted            = true
#     apply_immediately            = false
#   }
# }

# EC2 GitHub Runner 基础设施示例（可选；IAM 用户/策略 + 凭据存入 Secrets Manager + VPC/公有子网/安全组）
# regions 的 key 仅支持常用 19 个区域（见根 variables.tf 校验列表）；省略 vpc_cidr/subnet_cidr 时按 10.255.<index>.0/24 自动分配
# 注意：new AWS experience 为单区域项目，这里仅保留 us-east-1
# ec2_github_runner = {
#   tag_prefix = "ec2-github-runner"
#   regions = {
#     "us-east-1" = {}
#   }
# }
