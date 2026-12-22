# 通用编排层：所有 module 以 var.clusters 的 key 为实例键做 for_each，
# 每套环境/集群的差异化参数全部来自对应 envs/<env>/terraform.tfvars。

locals {
  # 公共子网 CIDR：显式配置优先，省略时按 VPC /16 自动推导（.1.0/24、.2.0/24），
  # 统一子网规划，避免手工填写漂移；网段规则见 README「网段规划」
  cluster_public_subnets = {
    for k, c in var.clusters : k => {
      az1 = coalesce(c.public_subnet_az1_cidr, cidrsubnet(c.vpc_cidr, 8, 1))
      az2 = coalesce(c.public_subnet_az2_cidr, cidrsubnet(c.vpc_cidr, 8, 2))
    }
  }

  # 私有子网 CIDR：显式配置优先，省略时按 VPC /16 自动推导（.32.0/19、.64.0/19），
  # 供 RDS DB Subnet Group 等数据服务使用（不占用公共子网与 .3-.31 数据服务预留段）
  cluster_private_subnets = {
    for k, c in var.clusters : k => {
      az1 = coalesce(c.private_subnet_az1_cidr, cidrsubnet(c.vpc_cidr, 3, 1))
      az2 = coalesce(c.private_subnet_az2_cidr, cidrsubnet(c.vpc_cidr, 3, 2))
    }
  }

  # EC2 GitHub Runner 区域 -> 10.255.<index>.0/24 固定映射（与 tmk-infra 保持一致，
  # 保证区域增减时 CIDR 分配稳定；需与 provider.tf 别名、variables.tf validation 同步）
  ec2_github_runner_region_cidr_index = {
    "af-south-1"     = 16
    "ap-east-1"      = 13
    "ap-northeast-1" = 2
    "ap-northeast-2" = 12
    "ap-northeast-3" = 21
    "ap-south-1"     = 18
    "ap-southeast-1" = 3
    "ap-southeast-2" = 17
    "ca-central-1"   = 19
    "eu-central-1"   = 1
    "eu-north-1"     = 20
    "eu-west-1"      = 8
    "eu-west-2"      = 9
    "eu-west-3"      = 10
    "sa-east-1"      = 7
    "us-east-1"      = 0
    "us-east-2"      = 4
    "us-west-1"      = 5
    "us-west-2"      = 6
  }

  # EC2 GitHub Runner 的 null 安全默认值（供 module 与区域模块复用）
  ec2_github_runner_tag_prefix             = var.ec2_github_runner == null ? "ec2-github-runner" : var.ec2_github_runner.tag_prefix
  ec2_github_runner_user_name              = var.ec2_github_runner == null ? "ec2-github-runner" : var.ec2_github_runner.iam_user_name
  ec2_github_runner_iam_path               = var.ec2_github_runner == null ? "/system/ec2-github-runner/" : var.ec2_github_runner.iam_path
  ec2_github_runner_policy_name            = var.ec2_github_runner == null ? "ec2-github-runner-policy" : var.ec2_github_runner.policy_name
  ec2_github_runner_allowed_instance_types = var.ec2_github_runner == null ? [] : var.ec2_github_runner.allowed_instance_types
  ec2_github_runner_allowed_regions        = var.ec2_github_runner == null ? [] : coalesce(var.ec2_github_runner.allowed_regions, keys(var.ec2_github_runner.regions))
  ec2_github_runner_tags                   = var.ec2_github_runner == null ? {} : var.ec2_github_runner.tags

  ec2_github_runner_regions = var.ec2_github_runner == null ? {} : {
    for region, cfg in var.ec2_github_runner.regions : region => {
      vpc_cidr    = cfg.vpc_cidr != null ? cfg.vpc_cidr : format("10.255.%d.0/24", local.ec2_github_runner_region_cidr_index[region])
      subnet_cidr = cfg.subnet_cidr != null ? cfg.subnet_cidr : cidrsubnet(cfg.vpc_cidr != null ? cfg.vpc_cidr : format("10.255.%d.0/24", local.ec2_github_runner_region_cidr_index[region]), 2, 0)
    }
  }
}

# 依赖顺序：vpc / security-group / iam 是 eks 的上游，eks 是 irsa 的上游；s3 独立创建；
# rds 依赖集群 vpc 的私有子网（子网组）与 VPC 网段（安全组）。

# VPC、公共/私有子网、NAT Gateway 与路由表
module "vpc" {
  for_each = var.clusters
  source   = "./modules/vpc"

  cluster_name            = each.value.cluster_name
  env                     = each.value.env
  type                    = each.value.type
  vpc_cidr                = each.value.vpc_cidr
  public_subnet_az1_cidr  = local.cluster_public_subnets[each.key].az1
  public_subnet_az2_cidr  = local.cluster_public_subnets[each.key].az2
  private_subnet_az1_cidr = local.cluster_private_subnets[each.key].az1
  private_subnet_az2_cidr = local.cluster_private_subnets[each.key].az2
}

# Worker 节点安全组（仅允许 VPC 内流量入站）
module "security_groups" {
  for_each = var.clusters
  source   = "./modules/security-group"

  vpc_id              = module.vpc[each.key].vpc_id
  vpc_cidr            = module.vpc[each.key].vpc_cidr
  cluster_name        = each.value.cluster_name
  env                 = each.value.env
  type                = each.value.type
  security_group_name = coalesce(each.value.security_group_name, "${each.value.cluster_name}-EKS-security-group")
}

# EKS 控制平面 Role、Worker Node Role 与 policy
module "iam" {
  for_each = var.clusters
  source   = "./modules/iam"

  cluster_name                 = each.value.cluster_name
  env                          = each.value.env
  type                         = each.value.type
  master_role_name             = each.value.master_role_name
  worker_role_name             = each.value.worker_role_name
  worker_instance_profile_name = each.value.worker_instance_profile_name
  autoscaler_policy_name       = each.value.autoscaler_policy_name
}

# EKS 控制平面、托管节点组、核心 Addon 与 OIDC Provider
module "eks" {
  for_each = var.clusters
  source   = "./modules/eks"

  # 确保 IAM policy attachment、子网与安全组均已完成后再创建/更新 EKS 资源
  depends_on = [module.vpc, module.security_groups, module.iam]

  cluster_name = each.value.cluster_name
  env          = each.value.env
  type         = each.value.type

  master_arn = module.iam[each.key].master_arn
  worker_arn = module.iam[each.key].worker_arn

  public_subnet_az1_id  = module.vpc[each.key].public_subnet_az1_id
  public_subnet_az2_id  = module.vpc[each.key].public_subnet_az2_id
  private_subnet_az1_id = module.vpc[each.key].private_subnet_az1_id
  private_subnet_az2_id = module.vpc[each.key].private_subnet_az2_id
  eks_security_group_id = module.security_groups[each.key].eks_security_group_id

  cluster_version    = each.value.cluster_version
  node_ami_version   = each.value.node_ami_version
  vpc_cni_version    = each.value.vpc_cni_version
  kube_proxy_version = each.value.kube_proxy_version
  coredns_version    = each.value.coredns_version
  extra_addons       = each.value.extra_addons
  cluster_log_types  = each.value.cluster_log_types
  kms_key_arn        = each.value.kms_key_arn

  endpoint_private_access      = each.value.endpoint_private_access
  endpoint_public_access       = each.value.endpoint_public_access
  endpoint_public_access_cidrs = each.value.endpoint_public_access_cidrs

  node_groups = each.value.node_groups

  # 集群管理访问（kubectl 登录）：可选 IAM Role + EKS Access Entry + 接入 IAM User
  admin_role_name              = each.value.admin_role_name
  admin_assume_role_principals = each.value.admin_assume_role_principals
  admin_user_name              = each.value.admin_user_name
}

# Cluster Autoscaler 专用 IRSA Role（不再把扩缩容权限挂在 Worker Node Role 上）
module "cluster_autoscaler_irsa" {
  for_each = var.clusters
  source   = "./modules/irsa"

  role_name            = coalesce(each.value.autoscaler_role_name, substr("${each.value.cluster_name}-cluster-autoscaler", 0, 64))
  oidc_provider_arn    = module.eks[each.key].oidc_provider_arn
  oidc_issuer_url      = module.eks[each.key].oidc_issuer_url
  namespace            = "kube-system"
  service_account_name = "cluster-autoscaler"
  policy_arns          = [module.iam[each.key].autoscaler_policy_arn]
  common_tags = {
    Env     = each.value.env
    Type    = each.value.type
    Cluster = each.value.cluster_name
  }
}

# S3 Bucket（按 s3_buckets map 独立创建，不依赖集群；可通过 env/type/cluster_name 关联标签）
module "s3" {
  for_each = var.s3_buckets
  source   = "./modules/s3"

  name                = each.key
  bucket_name         = each.value.bucket_name
  env                 = each.value.env
  type                = each.value.type
  cluster_name        = each.value.cluster_name
  versioning_enabled  = each.value.versioning_enabled
  force_destroy       = each.value.force_destroy
  kms_key_arn         = each.value.kms_key_arn
  block_public_access = each.value.block_public_access
  lifecycle_rules     = each.value.lifecycle_rules
  tags                = each.value.tags
}

# RDS 实例（按 rds_instances map 独立创建；通过 cluster_key 绑定集群 VPC 与私有子网）
module "rds" {
  for_each = var.rds_instances
  source   = "./modules/rds"

  identifier   = coalesce(each.value.identifier, each.key)
  env          = var.clusters[each.value.cluster_key].env
  type         = var.clusters[each.value.cluster_key].type
  cluster_name = var.clusters[each.value.cluster_key].cluster_name

  engine         = each.value.engine
  engine_version = each.value.engine_version
  instance_class = each.value.instance_class
  port           = each.value.port

  allocated_storage     = each.value.allocated_storage
  max_allocated_storage = each.value.max_allocated_storage
  storage_type          = each.value.storage_type
  iops                  = each.value.iops
  storage_encrypted     = each.value.storage_encrypted
  kms_key_arn           = each.value.kms_key_arn

  username = each.value.username
  db_name  = each.value.db_name

  backup_retention_period    = each.value.backup_retention_period
  backup_window              = each.value.backup_window
  maintenance_window         = each.value.maintenance_window
  multi_az                   = each.value.multi_az
  publicly_accessible        = each.value.publicly_accessible
  auto_minor_version_upgrade = each.value.auto_minor_version_upgrade
  apply_immediately          = each.value.apply_immediately
  deletion_protection        = each.value.deletion_protection
  skip_final_snapshot        = each.value.skip_final_snapshot
  final_snapshot_identifier  = each.value.final_snapshot_identifier

  parameter_group_family     = each.value.parameter_group_family
  parameter_group_parameters = each.value.parameter_group_parameters

  vpc_id                 = module.vpc[each.value.cluster_key].vpc_id
  vpc_cidr               = module.vpc[each.value.cluster_key].vpc_cidr
  subnet_ids             = [module.vpc[each.value.cluster_key].private_subnet_az1_id, module.vpc[each.value.cluster_key].private_subnet_az2_id]
  vpc_security_group_ids = each.value.vpc_security_group_ids
  allowed_cidr_blocks    = each.value.allowed_cidr_blocks
  tags                   = each.value.tags
}

# ElastiCache（Valkey / Redis）集群
module "elasticache" {
  for_each = var.elasticache_clusters
  source   = "./modules/elasticache"

  identifier   = coalesce(each.value.identifier, each.key)
  env          = var.clusters[each.value.cluster_key].env
  type         = var.clusters[each.value.cluster_key].type
  cluster_name = var.clusters[each.value.cluster_key].cluster_name

  engine             = each.value.engine
  engine_version     = each.value.engine_version
  node_type          = each.value.node_type
  num_cache_clusters = each.value.num_cache_clusters
  port               = each.value.port

  transit_encryption_enabled = each.value.transit_encryption_enabled
  at_rest_encryption_enabled = each.value.at_rest_encryption_enabled
  kms_key_id                 = each.value.kms_key_id
  automatic_failover_enabled = each.value.automatic_failover_enabled
  multi_az_enabled           = each.value.multi_az_enabled

  auto_minor_version_upgrade = each.value.auto_minor_version_upgrade
  apply_immediately          = each.value.apply_immediately
  maintenance_window         = each.value.maintenance_window
  snapshot_retention_limit   = each.value.snapshot_retention_limit
  snapshot_window            = each.value.snapshot_window

  vpc_id                 = module.vpc[each.value.cluster_key].vpc_id
  vpc_cidr               = module.vpc[each.value.cluster_key].vpc_cidr
  subnet_ids             = [module.vpc[each.value.cluster_key].private_subnet_az1_id, module.vpc[each.value.cluster_key].private_subnet_az2_id]
  vpc_security_group_ids = each.value.vpc_security_group_ids
  allowed_cidr_blocks    = each.value.allowed_cidr_blocks
  tags                   = each.value.tags
}

# DocumentDB 集群（通过 cluster_key 绑定集群 VPC 与私有子网）
module "docdb" {
  for_each = var.docdb_clusters
  source   = "./modules/docdb"

  identifier   = coalesce(each.value.identifier, each.key)
  env          = var.clusters[each.value.cluster_key].env
  type         = var.clusters[each.value.cluster_key].type
  cluster_name = var.clusters[each.value.cluster_key].cluster_name

  engine_version  = each.value.engine_version
  instance_class  = each.value.instance_class
  instance_count  = each.value.instance_count
  master_username = each.value.master_username
  port            = each.value.port

  backup_retention_period      = each.value.backup_retention_period
  preferred_backup_window      = each.value.preferred_backup_window
  preferred_maintenance_window = each.value.preferred_maintenance_window
  deletion_protection          = each.value.deletion_protection
  skip_final_snapshot          = each.value.skip_final_snapshot
  final_snapshot_identifier    = each.value.final_snapshot_identifier

  storage_encrypted               = each.value.storage_encrypted
  kms_key_arn                     = each.value.kms_key_arn
  apply_immediately               = each.value.apply_immediately
  enabled_cloudwatch_logs_exports = each.value.enabled_cloudwatch_logs_exports

  db_cluster_parameter_group_name = each.value.db_cluster_parameter_group_name
  parameter_group_family          = each.value.parameter_group_family
  parameter_group_parameters      = each.value.parameter_group_parameters

  vpc_id                 = module.vpc[each.value.cluster_key].vpc_id
  vpc_cidr               = module.vpc[each.value.cluster_key].vpc_cidr
  subnet_ids             = [module.vpc[each.value.cluster_key].private_subnet_az1_id, module.vpc[each.value.cluster_key].private_subnet_az2_id]
  vpc_security_group_ids = each.value.vpc_security_group_ids
  allowed_cidr_blocks    = each.value.allowed_cidr_blocks
  tags                   = each.value.tags
}

# 平台组件 IRSA Role（Teleport / Bytebase 等，支持内联 Policy JSON）
module "platform_irsa" {
  for_each = var.platform_irsa_roles
  source   = "./modules/irsa"

  role_name            = coalesce(each.value.role_name, substr("${var.clusters[each.value.cluster_key].cluster_name}-${each.key}", 0, 64))
  oidc_provider_arn    = module.eks[each.value.cluster_key].oidc_provider_arn
  oidc_issuer_url      = module.eks[each.value.cluster_key].oidc_issuer_url
  namespace            = each.value.namespace
  service_account_name = each.value.service_account_name
  policy_arns          = each.value.policy_arns
  # 内联 Policy：优先 inline_policy_json，否则读取 inline_policy_file（路径相对仓库根目录）
  inline_policy_json = each.value.inline_policy_json != null ? each.value.inline_policy_json : (
    each.value.inline_policy_file != null ? file(each.value.inline_policy_file) : null
  )
  common_tags = merge(
    {
      Env     = var.clusters[each.value.cluster_key].env
      Type    = var.clusters[each.value.cluster_key].type
      Cluster = var.clusters[each.value.cluster_key].cluster_name
    },
    each.value.tags,
  )
}

# EC2 GitHub Actions Runner：IAM 用户 + 最小权限 Policy + Access Key（存 Secrets Manager）
module "ec2_github_runner" {
  count  = var.ec2_github_runner == null ? 0 : 1
  source = "./modules/ec2-github-runner"

  user_name              = local.ec2_github_runner_user_name
  user_path              = local.ec2_github_runner_iam_path
  policy_name            = local.ec2_github_runner_policy_name
  tag_prefix             = local.ec2_github_runner_tag_prefix
  allowed_instance_types = local.ec2_github_runner_allowed_instance_types
  allowed_regions        = local.ec2_github_runner_allowed_regions
  tags                   = local.ec2_github_runner_tags
}

# ============================================================================
# 既有单集群 state 迁移：原 module.* -> module.*["prod-cluster"]
# - 若现有 state 对应的集群 key 不是 prod-cluster，请同步调整下方 key（或迁移前用 terraform state mv）
# - 新环境 state 中不存在旧地址时 Terraform 会忽略这些 moved 块，不影响新集群创建
# ============================================================================
moved {
  from = module.vpc
  to   = module.vpc["prod-cluster"]
}

moved {
  from = module.security_groups
  to   = module.security_groups["prod-cluster"]
}

moved {
  from = module.iam
  to   = module.iam["prod-cluster"]
}

moved {
  from = module.eks
  to   = module.eks["prod-cluster"]
}

moved {
  from = module.cluster_autoscaler_irsa
  to   = module.cluster_autoscaler_irsa["prod-cluster"]
}
