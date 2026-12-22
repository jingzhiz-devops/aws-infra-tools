# 生产环境 - 日本区域（ap-northeast-1 / Tokyo）
# 新建集群 + 独立 state（envs/prod/jp/backend.hcl），与 usa / dev 互不影响
region = "ap-northeast-1"

clusters = {
  "prod-jp-cluster" = {
    cluster_name    = "prod-jp-cluster"
    env             = "Prod"
    type            = "Production"
    cluster_version = "1.35"

    # 注意：IAM 是全局资源，不能复用 usa 的遗留名称（EKS-Master 等）；
    # 所有 IAM / Security Group / Launch Template / Node Group 名称均按 cluster_name 自动派生，与 usa 共存不冲突。

    # 锁定 Addon 版本（与 usa 生产一致，1.35 兼容版本，便于回滚）；升级 K8s 时同步修改，或删除这几行改为自动解析最新兼容版本
    vpc_cni_version    = "v1.23.2-eksbuild.12"
    kube_proxy_version = "v1.35.3-eksbuild.69"
    coredns_version    = "v1.14.7-eksbuild.35"

    # 额外 Addon 示例（version 省略时自动解析最新兼容版本）：
    # extra_addons = {
    #   "aws-ebs-csi-driver" = {}
    # }

    # 与 usa（默认 10.0.0.0/16）、dev（10.1.0.0/16）不重叠的 VPC 网段
    vpc_cidr               = "10.2.0.0/16"
    public_subnet_az1_cidr = "10.2.1.0/24"
    public_subnet_az2_cidr = "10.2.2.0/24"

    node_groups = {
      "default" = {
        instance_size   = "t3.medium"
        desired_size    = 3
        min_size        = 1
        max_size        = 7
        volume_size     = 20
        max_unavailable = 1
      }
    }

    # 生产环境建议限制公有 API Endpoint 来源 IP，例如：
    # endpoint_public_access_cidrs = ["203.0.113.10/32"]
  }
}

# S3 存储桶示例（可选，取消注释即可创建；key 为逻辑标识，bucket_name 留空时自动生成 <key>-<账号ID>）
# s3_buckets = {
#   "prod-jp-data" = {
#     env          = "Prod"
#     type         = "Production"
#     cluster_name = "prod-jp-cluster"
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
#   "pg-prod-apne1-saas" = {
#     cluster_key          = "prod-jp-cluster"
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
#   "valkey-prod-apne1-saas" = {
#     cluster_key                = "prod-jp-cluster"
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
# docdb_clusters = {
#   "docdb-prod-apne1-saas" = {
#     cluster_key                  = "prod-jp-cluster"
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

# EC2 GitHub Runner 基础设施示例（可选；IAM 用户/策略 + 凭据存入 Secrets Manager + 多区域 VPC/公有子网/安全组）
# regions 的 key 仅支持常用 19 个区域（见根 variables.tf 校验列表）；省略 vpc_cidr/subnet_cidr 时按 10.255.<index>.0/24 自动分配
# ec2_github_runner = {
#   tag_prefix = "ec2-github-runner"
#   regions = {
#     "ap-northeast-1" = {}
#     "ap-southeast-1" = {}
#     "us-west-2"      = {}
#   }
# }
