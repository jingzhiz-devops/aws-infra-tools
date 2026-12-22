region = "us-west-2"

clusters = {
  # 全新环境示例：所有全局唯一名称（IAM / Launch Template / Node Group / Security Group）均按 cluster_name 自动派生，
  # 与 prod-cluster 同账号同区域共存互不冲突。
  "dev-cluster" = {
    cluster_name    = "dev-cluster"
    env             = "Dev"
    type            = "Development"
    cluster_version = "1.35"

    # 核心 Addon 版本留空表示自动解析与 cluster_version 兼容的最新版本；
    # 如需锁定版本，取消注释并填写（示例为 1.35 最新兼容版本）：
    # vpc_cni_version    = "v1.23.2-eksbuild.12"
    # kube_proxy_version = "v1.35.3-eksbuild.69"
    # coredns_version    = "v1.14.7-eksbuild.35"

    # 与 prod 不重叠的 VPC 网段
    vpc_cidr               = "10.1.0.0/16"
    public_subnet_az1_cidr = "10.1.1.0/24"
    public_subnet_az2_cidr = "10.1.2.0/24"

    node_groups = {
      "default" = {
        instance_size = "t3.medium"
        desired_size  = 2
        min_size      = 1
        max_size      = 4
        volume_size   = 20
      }

      # 扩展示例：如需再增加一个 Spot 节点组，取消注释即可（无需改任何模板代码）
      # "spot" = {
      #   instance_size = "t3.medium"
      #   capacity_type = "SPOT"
      #   desired_size  = 1
      #   min_size      = 0
      #   max_size      = 3
      #   labels        = { workload = "batch" }
      #   taints = [
      #     { key = "spot", value = "true", effect = "NO_SCHEDULE" }
      #   ]
      # }
    }
  }
}

# S3 存储桶示例（可选，取消注释即可创建；key 为逻辑标识，bucket_name 留空时自动生成 <key>-<账号ID>）
# s3_buckets = {
#   "dev-data" = {
#     env          = "Dev"
#     type         = "Development"
#     cluster_name = "dev-cluster"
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
#   "pg-dev-usw2-app" = {
#     cluster_key       = "dev-cluster"
#     engine            = "postgres"
#     engine_version    = "17.6"
#     instance_class    = "db.t4g.small"
#     allocated_storage = 20
#     username          = "app"
#     db_name           = "app"
#     # 开发环境：关闭自动备份、删除时不留快照，便于快速销毁
#     backup_retention_period = 0
#     skip_final_snapshot     = true
#     # 如需跨 VPC 访问，按网段规划放行其他环境网段：
#     # allowed_cidr_blocks = ["10.0.0.0/16"]
#   }
# }

# ElastiCache 示例（可选，valkey/redis 兼容；部署在所属集群 VPC 私有子网中；开发环境单节点关闭 HA 便于快速销毁）
# elasticache_clusters = {
#   "valkey-dev-usw2-cache" = {
#     cluster_key        = "dev-cluster"
#     engine             = "valkey"
#     engine_version     = "8.0"
#     node_type          = "cache.t4g.micro"
#     num_cache_clusters = 1
#     # 单节点时 automatic_failover_enabled / multi_az_enabled 必须为 false
#     automatic_failover_enabled = false
#     multi_az_enabled           = false
#     snapshot_retention_limit   = 0
#     # 开启 TLS 会自动生成 auth_token 并存入 Secrets Manager（输出 auth_token_secret_arn）
#     transit_encryption_enabled = false
#   }
# }

# DocumentDB 示例（可选，MongoDB 兼容；部署在所属集群 VPC 私有子网中，主用户密码由 AWS 托管存入 Secrets Manager）
# docdb_clusters = {
#   "docdb-dev-usw2-app" = {
#     cluster_key             = "dev-cluster"
#     engine_version          = "8.0.0"
#     master_username         = "root"
#     instance_class          = "db.t4g.medium"
#     instance_count          = 1
#     backup_retention_period = 0
#     skip_final_snapshot     = true
#   }
# }

# EC2 GitHub Runner 基础设施示例（可选；创建 IAM 用户/策略 + 凭据存入 Secrets Manager + 各区域 VPC/公有子网/安全组）
# regions 的 key 仅支持常用 19 个区域（见根 variables.tf 校验列表）；省略 vpc_cidr/subnet_cidr 时按 10.255.<index>.0/24 自动分配
# ec2_github_runner = {
#   regions = {
#     "us-west-2" = {}
#   }
# }
