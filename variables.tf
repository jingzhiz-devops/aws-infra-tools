# AWS Region（所有集群共用；如需跨 Region 多集群，可按 Region 拆分独立目录/state）
variable "region" {
  description = "AWS 资源部署区域"
  type        = string
}

# 多集群定义：key 为集群标识（用于 state 地址与资源命名隔离，建议与 cluster_name 保持一致）
variable "clusters" {
  description = <<-EOT
    EKS 集群定义 Map，key 为集群标识（用于 state 与资源隔离）。
    每个集群可独立配置版本、Addon、网络 CIDR、标签与节点组；新增集群/节点组只需在 tfvars 中追加配置。
  EOT

  type = map(object({
    # ==== 基础标识 ====
    cluster_name = string
    env          = optional(string, "Dev")
    type         = optional(string, "Development")

    # ==== 版本与升级控制 ====
    cluster_version = string
    # 节点 AMI 使用的 Kubernetes 版本；null 表示跟随 cluster_version。
    # 分阶段升级时可先固定为旧版本（只升控制平面/Addon），再更新为新版本滚动节点。
    node_ami_version = optional(string)

    # 核心 Addon 版本；null 表示自动解析与 cluster_version 兼容的最新版本
    vpc_cni_version    = optional(string)
    kube_proxy_version = optional(string)
    coredns_version    = optional(string)
    # 额外 Addon（如 aws-ebs-csi-driver / eks-pod-identity-agent），
    # version 省略或 null 时自动解析最新兼容版本；
    # service_account_role_arn 省略时，aws-ebs-csi-driver 由 EKS 模块自动创建并绑定专用 IRSA Role
    extra_addons = optional(map(object({
      version                  = optional(string)
      service_account_role_arn = optional(string)
    })), {})

    # ==== 控制平面 ====
    cluster_log_types            = optional(list(string), ["api", "audit", "authenticator", "controllerManager", "scheduler"])
    kms_key_arn                  = optional(string)
    endpoint_private_access      = optional(bool, true)
    endpoint_public_access       = optional(bool, true)
    endpoint_public_access_cidrs = optional(list(string), ["0.0.0.0/0"])

    # ==== 网络 ====
    # 统一按 /16 规划 VPC 网段（见 README「网段规划」）；新增环境按 10.x.0.0/16 顺延分配，避免未来互通时冲突
    vpc_cidr = optional(string, "10.0.0.0/16")
    # 公共子网 CIDR：省略时按 vpc_cidr 自动推导（.1.0/24 / .2.0/24）；显式填写时需为该 /16 内的规范 /24
    public_subnet_az1_cidr = optional(string)
    public_subnet_az2_cidr = optional(string)
    # 私有子网 CIDR（Worker 节点与 RDS 等数据服务使用）：省略时按 vpc_cidr 自动推导（.32.0/19 / .64.0/19）；显式填写时需为该 /16 内的规范 /19 且位于 .32 之后
    private_subnet_az1_cidr = optional(string)
    private_subnet_az2_cidr = optional(string)

    # ==== 全局唯一资源命名（不填时按 cluster_name 派生，多集群同账号/同区域互不冲突） ====
    # 兼容既有资源时可显式指定旧名称
    security_group_name          = optional(string)
    master_role_name             = optional(string)
    worker_role_name             = optional(string)
    worker_instance_profile_name = optional(string)
    autoscaler_policy_name       = optional(string)
    autoscaler_role_name         = optional(string)

    # ==== 集群管理访问（kubectl 登录） ====
    # 集群管理 IAM Role 名称；设置后创建 Role + EKS Access Entry 授予 AmazonEKSClusterAdminPolicy，省略/null 不创建
    admin_role_name = optional(string)
    # 允许 AssumeRole 到该 Role 的 IAM principal ARN 列表；省略时默认为当前账号 root
    admin_assume_role_principals = optional(list(string), [])
    # 集群管理接入 IAM User 名称（可选）：仅允许 AssumeRole 到该 Role 与 eks:DescribeCluster，供 kubectl 使用；
    # 由于 root 账号不能 AssumeRole，需要该 IAM User 作为登录入口；省略/null 不创建
    admin_user_name = optional(string)

    # ==== 托管节点组 Map（key 为节点组标识；不填时默认一个 default 节点组） ====
    node_groups = optional(map(object({
      instance_size        = optional(string, "t3.medium")
      desired_size         = optional(number, 3)
      min_size             = optional(number, 1)
      max_size             = optional(number, 7)
      volume_size          = optional(number, 20)
      max_unavailable      = optional(number, 1)
      ami_id               = optional(string)
      capacity_type        = optional(string, "ON_DEMAND")
      labels               = optional(map(string), {})
      launch_template_name = optional(string)
      node_group_name      = optional(string)
      taints = optional(list(object({
        key    = string
        value  = optional(string)
        effect = string
      })), [])
    })), { default = {} })
  }))

  validation {
    condition = alltrue([
      for c in values(var.clusters) : can(regex("^[0-9A-Za-z][A-Za-z0-9_-]{0,99}$", c.cluster_name))
    ])
    error_message = "cluster_name 只能包含字母、数字、连字符和下划线，长度 1-100，且必须以字母或数字开头。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) : try(
        can(cidrnetmask(c.vpc_cidr)) &&
        endswith(c.vpc_cidr, "/16") &&
        cidrhost(c.vpc_cidr, 0) == split("/", c.vpc_cidr)[0],
        false
      )
    ])
    error_message = "vpc_cidr 必须为规范的 /16 IPv4 网段（如 10.3.0.0/16，网络地址不含主机位）。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [
        for s in [c.public_subnet_az1_cidr, c.public_subnet_az2_cidr] :
        s == null ? true : try(
          can(cidrnetmask(s)) &&
          endswith(s, "/24") &&
          cidrhost(s, 0) == split("/", s)[0] &&
          startswith(s, "${join(".", slice(split(".", c.vpc_cidr), 0, 2))}."),
          false
        )
      ]
    ]))
    error_message = "public_subnet_az*_cidr 必须为所在 VPC /16 网段内的规范 /24 子网（如 10.2.1.0/24）；省略时自动推导。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) :
      c.public_subnet_az1_cidr == null ||
      c.public_subnet_az2_cidr == null ||
      c.public_subnet_az1_cidr != c.public_subnet_az2_cidr
    ])
    error_message = "public_subnet_az1_cidr 与 public_subnet_az2_cidr 不能相同。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [
        for s in [c.private_subnet_az1_cidr, c.private_subnet_az2_cidr] :
        s == null ? true : try(
          can(cidrnetmask(s)) &&
          endswith(s, "/19") &&
          cidrhost(s, 0) == split("/", s)[0] &&
          startswith(s, "${join(".", slice(split(".", c.vpc_cidr), 0, 2))}.") &&
          tonumber(split(".", s)[2]) >= 32,
          false
        )
      ]
    ]))
    error_message = "private_subnet_az*_cidr 必须为所在 VPC /16 网段内的规范 /19 子网且位于 .32 之后（如 10.2.32.0/19，不占用公共子网与数据服务预留段）；省略时自动推导。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) :
      c.private_subnet_az1_cidr == null ||
      c.private_subnet_az2_cidr == null ||
      c.private_subnet_az1_cidr != c.private_subnet_az2_cidr
    ])
    error_message = "private_subnet_az1_cidr 与 private_subnet_az2_cidr 不能相同。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) : can(regex("^1\\.[0-9]+$", c.cluster_version))
    ])
    error_message = "cluster_version 格式必须为 1.x，例如 1.35。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) : c.node_ami_version == null || can(regex("^1\\.[0-9]+$", c.node_ami_version))
    ])
    error_message = "node_ami_version 格式必须为 1.x（例如 1.35），或留空跟随 cluster_version。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [
        for l in c.cluster_log_types : contains(["api", "audit", "authenticator", "controllerManager", "scheduler"], l)
      ]
    ]))
    error_message = "cluster_log_types 仅支持 api、audit、authenticator、controllerManager、scheduler。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [length(c.node_groups) > 0]
    ]))
    error_message = "每个集群至少需要定义一个节点组（node_groups 不能为空）。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [
        for ng in values(c.node_groups) : (
          ng.min_size >= 1 &&
          ng.max_size >= ng.min_size &&
          ng.desired_size >= ng.min_size &&
          ng.desired_size <= ng.max_size &&
          ng.volume_size >= 20 &&
          contains(["ON_DEMAND", "SPOT"], ng.capacity_type) &&
          alltrue([for t in ng.taints : contains(["NO_SCHEDULE", "NO_EXECUTE", "PREFER_NO_SCHEDULE"], t.effect)])
        )
      ]
    ]))
    error_message = "节点组参数不合法：需满足 min_size >= 1、min_size <= desired_size <= max_size、volume_size >= 20、capacity_type 为 ON_DEMAND/SPOT、taint effect 为 NO_SCHEDULE/NO_EXECUTE/PREFER_NO_SCHEDULE。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) :
      c.admin_role_name == null || can(regex("^[0-9A-Za-z+=,.@_-]{1,64}$", c.admin_role_name))
    ])
    error_message = "admin_role_name 只能包含字母、数字及 +=,.@_-，长度 1-64（IAM Role 命名规则）。"
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.clusters) : [
        for p in c.admin_assume_role_principals :
        can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(root|role/.+|user/.+)$", p))
      ]
    ]))
    error_message = "admin_assume_role_principals 必须为 IAM principal ARN（root / role/<name> / user/<name>）。"
  }

  validation {
    condition = alltrue([
      for c in values(var.clusters) :
      c.admin_user_name == null || (
        c.admin_role_name != null &&
        can(regex("^[0-9A-Za-z+=,.@_-]{1,64}$", c.admin_user_name))
      )
    ])
    error_message = "admin_user_name 只能包含字母、数字及 +=,.@_-，长度 1-64，且必须同时设置 admin_role_name。"
  }
}

# S3 存储桶定义：key 为存储桶逻辑标识（进入 state 地址 module.s3["<key>"]）
# 与集群解耦：可建共享桶，也可通过 env/type/cluster_name 关联到某集群便于标签与成本归集
variable "s3_buckets" {
  description = <<-EOT
    S3 存储桶定义 Map，key 为存储桶逻辑标识。
    bucket_name 省略时自动生成 <key>-<account_id>（含账号 ID，保证全局唯一）。
  EOT

  type = map(object({
    # 实际桶名（全局唯一、小写 3-63 字符）；省略时自动生成 <key>-<account_id>
    bucket_name = optional(string)

    # ==== 标签归类 ====
    env          = optional(string, "Shared")
    type         = optional(string, "Shared")
    cluster_name = optional(string, "shared")

    # ==== 安全与生命周期 ====
    versioning_enabled = optional(bool, true)
    force_destroy      = optional(bool, false)
    # 为空使用 SSE-S3（AES256）；提供 KMS Key ARN 时使用 SSE-KMS
    kms_key_arn         = optional(string)
    block_public_access = optional(bool, true)

    lifecycle_rules = optional(list(object({
      id                                     = string
      enabled                                = optional(bool, true)
      prefix                                 = optional(string, "")
      expiration_days                        = optional(number)
      noncurrent_expiration_days             = optional(number)
      abort_incomplete_multipart_upload_days = optional(number)
    })), [])

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for b in values(var.s3_buckets) : b.bucket_name == null || can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", b.bucket_name))
    ])
    error_message = "s3_buckets[*].bucket_name 必须为 3-63 位小写字母、数字、点或连字符，且以字母或数字开头和结尾。"
  }
}

# RDS 数据库实例定义：key 为实例逻辑标识（进入 state 地址 module.rds["<key>"]）
# 与集群解耦但通过 cluster_key 绑定到某个集群的 VPC / 私有子网；
# 主用户密码由 AWS 托管并存入 Secrets Manager（manage_master_user_password），state 中不保存明文密码
variable "rds_instances" {
  description = <<-EOT
    RDS 数据库实例定义 Map（支持 MySQL / PostgreSQL），key 为逻辑标识。
    实例部署在所属集群 VPC 的私有子网（.32.0/19 / .64.0/19）中，可通过 allowed_cidr_blocks 放行其他网段访问。
  EOT

  type = map(object({
    # 所属集群 key（var.clusters 的 key），决定 VPC、私有子网与标签
    cluster_key = string

    # ==== 基础标识 ====
    # 实例标识符（区域唯一，1-63 位字母/数字/连字符，字母开头且不以连字符结尾）；省略时等于 map key
    # 命名建议 <engine>-<env>-<region-short>-<name>，如 pg-prod-usw2-saas、mysql-dev-usw2-zadig
    identifier = optional(string)

    # ==== 引擎与规格 ====
    # mysql 或 postgres
    engine = optional(string, "postgres")
    # 引擎版本，如 "17.6"（PostgreSQL）、"8.4.8"（MySQL）；省略使用 AWS 默认版本
    engine_version = optional(string)
    instance_class = optional(string, "db.t4g.small")
    # 监听端口；省略时按引擎默认（MySQL 3306 / PostgreSQL 5432）
    port = optional(number)

    # ==== 存储 ====
    allocated_storage = optional(number, 20)
    # 存储自动扩容上限（GB）；省略不启用（存储只能扩不能缩）
    max_allocated_storage = optional(number)
    # gp2 / gp3 / io1 / io2
    storage_type = optional(string, "gp3")
    # 预置 IOPS（仅 io1 / io2 需要）
    iops              = optional(number)
    storage_encrypted = optional(bool, true)
    # 省略使用 AWS 托管 RDS 密钥
    kms_key_arn = optional(string)

    # ==== 账号与初始库 ====
    username = string
    db_name  = optional(string)

    # ==== 备份与维护 ====
    # 自动备份保留天数（0 关闭自动备份；1-35 为保留天数）
    backup_retention_period = optional(number, 0)
    backup_window           = optional(string)
    maintenance_window      = optional(string)
    multi_az                = optional(bool, false)
    publicly_accessible     = optional(bool, false)
    # 默认关闭自动小版本升级，避免维护窗口内自动升级导致不可用
    auto_minor_version_upgrade = optional(bool, false)
    apply_immediately          = optional(bool, false)
    deletion_protection        = optional(bool, false)
    # 删除时跳过最终快照（开发/测试可 true；生产建议 false）
    skip_final_snapshot       = optional(bool, false)
    final_snapshot_identifier = optional(string)

    # ==== 参数组 ====
    # 参数组族；省略时由 engine + engine_version 推导（postgres17 / mysql8.4）
    parameter_group_family     = optional(string)
    parameter_group_parameters = optional(map(string), {})

    # ==== 网络与安全 ====
    # 除 VPC 网段外额外放行的来源 CIDR（如 10.3.0.0/16、203.0.113.10/32）
    allowed_cidr_blocks = optional(list(string), [])
    # 额外附加的安全组 ID
    vpc_security_group_ids = optional(list(string), [])

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for r in values(var.rds_instances) : contains(keys(var.clusters), r.cluster_key)
    ])
    error_message = "rds_instances[*].cluster_key 必须存在于 var.clusters 的 key 中。"
  }

  validation {
    condition = alltrue([
      for k, r in var.rds_instances : try(
        length(coalesce(r.identifier, k)) <= 63 &&
        can(regex("^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)*$", coalesce(r.identifier, k))),
        false
      )
    ])
    error_message = "rds_instances 的 identifier（或 map key）必须为 1-63 位字母/数字/连字符，以字母开头、不以连字符结尾且不含连续连字符（如 pg-prod-usw2-saas）。"
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.rds_instances) : [
        contains(["mysql", "postgres"], r.engine),
        contains(["gp2", "gp3", "io1", "io2"], r.storage_type),
      ]
    ]))
    error_message = "rds_instances[*] 的 engine 仅支持 mysql / postgres，storage_type 仅支持 gp2 / gp3 / io1 / io2。"
  }

  validation {
    condition = alltrue([
      for r in values(var.rds_instances) : (
        r.allocated_storage >= 20 &&
        (r.max_allocated_storage == null || r.max_allocated_storage >= r.allocated_storage) &&
        r.backup_retention_period >= 0 && r.backup_retention_period <= 35 &&
        (r.port == null || (r.port >= 1150 && r.port <= 65535))
      )
    ])
    error_message = "RDS 规格参数不合法：allocated_storage >= 20；max_allocated_storage 需 >= allocated_storage；backup_retention_period 取值 0-35；port 取值 1150-65535 或留空。"
  }

  validation {
    condition = alltrue(flatten([
      for r in values(var.rds_instances) : [
        for c in r.allowed_cidr_blocks : can(cidrnetmask(c))
      ]
    ]))
    error_message = "rds_instances[*].allowed_cidr_blocks 必须为合法的 IPv4 CIDR（如 10.3.0.0/16、203.0.113.10/32）。"
  }

  validation {
    condition = alltrue([
      for r in values(var.rds_instances) :
      length(r.parameter_group_parameters) == 0 ||
      r.parameter_group_family != null ||
      r.engine_version != null
    ])
    error_message = "配置 parameter_group_parameters 时必须提供 parameter_group_family 或 engine_version（用于推导参数组族）。"
  }
}

# ElastiCache（Valkey / Redis）集群定义：key 为逻辑标识（进入 state 地址 module.elasticache["<key>"]）
# 开启 transit_encryption_enabled 时自动生成随机 auth token 并写入 AWS Secrets Manager
variable "elasticache_clusters" {
  description = <<-EOT
    ElastiCache（Valkey / Redis）集群定义 Map，key 为逻辑标识。
    集群部署在所属集群 VPC 的私有子网中，可通过 allowed_cidr_blocks 放行其他网段访问；
    TLS 开启时认证 token 自动写入 Secrets Manager（JSON 字段 username / password）。
  EOT

  type = map(object({
    # 所属集群 key（var.clusters 的 key），决定 VPC、私有子网与标签
    cluster_key = string

    # 集群标识符（区域唯一，最长 40 位字母/数字/连字符，字母开头且不以连字符结尾）；省略时等于 map key
    identifier = optional(string)

    # ==== 引擎与规格 ====
    # valkey 或 redis
    engine         = optional(string, "valkey")
    engine_version = optional(string, "8.0")
    node_type      = optional(string, "cache.t4g.small")
    # 节点数量（1-6；生产建议 >= 2 实现主从高可用）
    num_cache_clusters = optional(number, 2)
    port               = optional(number, 6379)

    # ==== 加密与高可用 ====
    transit_encryption_enabled = optional(bool, false)
    # 静态加密；省略时跟随 transit_encryption_enabled（与 tmk-infra 一致）
    at_rest_encryption_enabled = optional(bool)
    # 省略使用 AWS 托管 ElastiCache 密钥（需开启静态加密）
    kms_key_id                 = optional(string)
    automatic_failover_enabled = optional(bool, true)
    multi_az_enabled           = optional(bool, true)

    # ==== 运维 ====
    auto_minor_version_upgrade = optional(bool, true)
    apply_immediately          = optional(bool, false)
    maintenance_window         = optional(string)
    # 快照保留天数（0-35）；省略使用 AWS 默认
    snapshot_retention_limit = optional(number)
    snapshot_window          = optional(string)

    # ==== 网络与安全 ====
    allowed_cidr_blocks    = optional(list(string), [])
    vpc_security_group_ids = optional(list(string), [])

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for e in values(var.elasticache_clusters) : contains(keys(var.clusters), e.cluster_key)
    ])
    error_message = "elasticache_clusters[*].cluster_key 必须存在于 var.clusters 的 key 中。"
  }

  validation {
    condition = alltrue([
      for k, e in var.elasticache_clusters : try(
        length(coalesce(e.identifier, k)) <= 40 &&
        can(regex("^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)*$", coalesce(e.identifier, k))),
        false
      )
    ])
    error_message = "elasticache_clusters 的 identifier（或 map key）必须为 1-40 位字母/数字/连字符，以字母开头、不以连字符结尾且不含连续连字符。"
  }

  validation {
    condition = alltrue(flatten([
      for e in values(var.elasticache_clusters) : [
        contains(["valkey", "redis"], e.engine),
        e.num_cache_clusters >= 1 && e.num_cache_clusters <= 6,
        e.port >= 1 && e.port <= 65535,
        e.snapshot_retention_limit == null || (e.snapshot_retention_limit >= 0 && e.snapshot_retention_limit <= 35),
      ]
    ]))
    error_message = "ElastiCache 参数不合法：engine 仅支持 valkey / redis；num_cache_clusters 取值 1-6；port 取值 1-65535；snapshot_retention_limit 取值 0-35 或留空。"
  }

  validation {
    condition = alltrue([
      for e in values(var.elasticache_clusters) : (
        (e.num_cache_clusters >= 2 || (!e.automatic_failover_enabled && !e.multi_az_enabled)) &&
        (!e.multi_az_enabled || e.automatic_failover_enabled)
      )
    ])
    error_message = "ElastiCache 高可用约束：num_cache_clusters < 2 时必须同时关闭 automatic_failover_enabled 与 multi_az_enabled；开启 multi_az_enabled 时必须开启 automatic_failover_enabled。"
  }

  validation {
    condition = alltrue(flatten([
      for e in values(var.elasticache_clusters) : [
        for c in e.allowed_cidr_blocks : can(cidrnetmask(c))
      ]
    ]))
    error_message = "elasticache_clusters[*].allowed_cidr_blocks 必须为合法的 IPv4 CIDR。"
  }
}

# DocumentDB 集群定义：key 为逻辑标识（进入 state 地址 module.docdb["<key>"]）
# 主用户密码由 AWS 托管并存入 Secrets Manager（manage_master_user_password）
variable "docdb_clusters" {
  description = <<-EOT
    DocumentDB 集群定义 Map，key 为逻辑标识。
    集群部署在所属集群 VPC 的私有子网中，可通过 allowed_cidr_blocks 放行其他网段访问。
  EOT

  type = map(object({
    # 所属集群 key（var.clusters 的 key），决定 VPC、私有子网与标签
    cluster_key = string

    # ==== 基础标识 ====
    # 集群标识符（区域唯一，1-63 位字母/数字/连字符，字母开头且不以连字符结尾）；省略时等于 map key
    identifier = optional(string)

    # ==== 引擎与规格 ====
    # 引擎版本，如 "8.0.0" / "5.0.0"；省略使用 AWS 默认版本
    engine_version = optional(string)
    instance_class = optional(string, "db.t4g.medium")
    # 实例数量（1-16；生产建议 >= 2 实现跨 AZ 高可用）
    instance_count  = optional(number, 1)
    master_username = string
    port            = optional(number, 27017)

    # ==== 备份与维护 ====
    backup_retention_period      = optional(number, 0)
    preferred_backup_window      = optional(string)
    preferred_maintenance_window = optional(string)
    deletion_protection          = optional(bool, false)
    skip_final_snapshot          = optional(bool, false)
    final_snapshot_identifier    = optional(string)

    # ==== 存储与加密 ====
    storage_encrypted = optional(bool, true)
    kms_key_arn       = optional(string)

    apply_immediately = optional(bool, false)
    # 导出到 CloudWatch Logs 的日志类型：audit、profiler、error
    enabled_cloudwatch_logs_exports = optional(list(string), [])

    # ==== 参数组 ====
    db_cluster_parameter_group_name = optional(string)
    parameter_group_family          = optional(string)
    parameter_group_parameters      = optional(map(string), {})

    # ==== 网络与安全 ====
    allowed_cidr_blocks    = optional(list(string), [])
    vpc_security_group_ids = optional(list(string), [])

    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for d in values(var.docdb_clusters) : contains(keys(var.clusters), d.cluster_key)
    ])
    error_message = "docdb_clusters[*].cluster_key 必须存在于 var.clusters 的 key 中。"
  }

  validation {
    condition = alltrue([
      for k, d in var.docdb_clusters : try(
        length(coalesce(d.identifier, k)) <= 63 &&
        can(regex("^[a-zA-Z][a-zA-Z0-9]*(-[a-zA-Z0-9]+)*$", coalesce(d.identifier, k))),
        false
      )
    ])
    error_message = "docdb_clusters 的 identifier（或 map key）必须为 1-63 位字母/数字/连字符，以字母开头、不以连字符结尾且不含连续连字符。"
  }

  validation {
    condition = alltrue([
      for d in values(var.docdb_clusters) : (
        d.instance_count >= 1 && d.instance_count <= 16 &&
        d.port >= 1150 && d.port <= 65535 &&
        d.backup_retention_period >= 0 && d.backup_retention_period <= 35
      )
    ])
    error_message = "DocumentDB 规格参数不合法：instance_count 取值 1-16；port 取值 1150-65535；backup_retention_period 取值 0-35。"
  }

  validation {
    condition = alltrue(flatten([
      for d in values(var.docdb_clusters) : [
        for l in d.enabled_cloudwatch_logs_exports : contains(["audit", "profiler", "error"], l)
      ]
    ]))
    error_message = "docdb_clusters[*].enabled_cloudwatch_logs_exports 仅支持 audit、profiler、error。"
  }

  validation {
    condition = alltrue(flatten([
      for d in values(var.docdb_clusters) : [
        for c in d.allowed_cidr_blocks : can(cidrnetmask(c))
      ]
    ]))
    error_message = "docdb_clusters[*].allowed_cidr_blocks 必须为合法的 IPv4 CIDR。"
  }

  validation {
    condition = alltrue([
      for d in values(var.docdb_clusters) :
      length(d.parameter_group_parameters) == 0 ||
      d.parameter_group_family != null ||
      d.engine_version != null
    ])
    error_message = "配置 parameter_group_parameters 时必须提供 parameter_group_family 或 engine_version（用于推导参数组族）。"
  }
}

# EC2 GitHub Actions Runner 基础设施（IAM 用户 + 凭证 Secret + 每区域最小 VPC），参考 tmk-infra
# null 表示不创建
variable "ec2_github_runner" {
  description = <<-EOT
    EC2 GitHub Actions Runner 基础设施配置（参考 tmk-infra pkg/aws/ec2-github-runner）。
    - 创建 IAM 用户 / 最小权限 Policy，Access Key 存入 Secrets Manager（<tag_prefix>/credentials-<hex>）
    - regions 的每个 key 会在对应区域创建一套最小 VPC（默认 10.255.<index>.0/24 + 子网 10.255.<index>.0/26）
    - 支持的区域见 validation 列表（与 provider.tf 的别名、main.tf 的 CIDR 索引保持一致）
  EOT

  type = object({
    tag_prefix    = optional(string, "ec2-github-runner")
    iam_user_name = optional(string, "ec2-github-runner")
    iam_path      = optional(string, "/system/ec2-github-runner/")
    policy_name   = optional(string, "ec2-github-runner-policy")

    allowed_instance_types = optional(list(string), [
      "t3.*",
      "t3a.*",
      "t4g.*",
      "m5.*",
      "m5a.*",
      "m6g.*",
      "c5.*",
      "c5a.*",
      "c6g.*",
    ])
    # IAM Policy aws:RequestedRegion 允许的区域；省略默认取 regions 的 key（必须是 regions 的子集）
    allowed_regions = optional(list(string))

    # key 为区域名，value 可覆盖默认 CIDR（vpc_cidr 默认 10.255.<index>.0/24；subnet_cidr 默认 vpc 的第一个 /26）
    regions = map(object({
      vpc_cidr    = optional(string)
      subnet_cidr = optional(string)
    }))

    tags = optional(map(string), {})
  })
  default = null

  validation {
    condition     = var.ec2_github_runner == null ? true : length(var.ec2_github_runner.regions) > 0
    error_message = "ec2_github_runner.regions 不能为空。"
  }

  validation {
    condition = var.ec2_github_runner == null ? true : alltrue([
      for region in keys(var.ec2_github_runner.regions) : contains([
        "af-south-1",
        "ap-east-1",
        "ap-northeast-1",
        "ap-northeast-2",
        "ap-northeast-3",
        "ap-south-1",
        "ap-southeast-1",
        "ap-southeast-2",
        "ca-central-1",
        "eu-central-1",
        "eu-north-1",
        "eu-west-1",
        "eu-west-2",
        "eu-west-3",
        "sa-east-1",
        "us-east-1",
        "us-east-2",
        "us-west-1",
        "us-west-2",
      ], region)
    ])
    error_message = "ec2_github_runner.regions 包含不支持的区域；支持区域见 provider.tf 别名列表（af-south-1、ap-east-1、ap-northeast-1/2/3、ap-south-1、ap-southeast-1/2、ca-central-1、eu-central-1、eu-north-1、eu-west-1/2/3、sa-east-1、us-east-1/2、us-west-1/2）。"
  }

  validation {
    condition = var.ec2_github_runner == null ? true : alltrue(flatten([
      for r in values(var.ec2_github_runner.regions) : [
        r.vpc_cidr == null ? true : try(can(cidrnetmask(r.vpc_cidr)) && endswith(r.vpc_cidr, "/24"), false),
        r.subnet_cidr == null ? true : try(can(cidrnetmask(r.subnet_cidr)) && endswith(r.subnet_cidr, "/26"), false),
      ]
    ]))
    error_message = "ec2_github_runner.regions[*].vpc_cidr 必须为 /24 IPv4 网段（如 10.255.0.0/24），subnet_cidr 必须为 /26 IPv4 网段（如 10.255.0.0/26）。"
  }

  validation {
    condition = var.ec2_github_runner == null ? true : (
      var.ec2_github_runner.allowed_regions == null ? true : alltrue([
        for region in var.ec2_github_runner.allowed_regions : contains(keys(var.ec2_github_runner.regions), region)
      ])
    )
    error_message = "ec2_github_runner.allowed_regions 省略时默认取 regions 的 key；显式指定时必须是 regions 的子集。"
  }
}

# 平台组件 IRSA Role（Teleport / Bytebase 等需要集群内 ServiceAccount 访问 AWS 的场景）
# key 为逻辑标识，默认 role_name 为 <cluster_name>-<key>（截断至 64 字符）
variable "platform_irsa_roles" {
  description = <<-EOT
    平台组件 IRSA Role 定义 Map，key 为逻辑标识。
    通过 cluster_key 绑定到某个 EKS 集群的 OIDC Provider，支持附加托管 Policy（policy_arns）
    与内联 Policy（inline_policy_json 直接写 JSON，或 inline_policy_file 引用相对仓库根目录的 JSON 文件，
    如 Teleport 的 DynamoDB/S3 权限、AWS Load Balancer Controller 权限、Bytebase 的 Secrets Manager 权限）。
    两者互斥，同时省略时不创建内联 Policy。
  EOT

  type = map(object({
    cluster_key          = string
    namespace            = string
    service_account_name = string
    role_name            = optional(string)
    policy_arns          = optional(list(string), [])
    inline_policy_json   = optional(string)
    inline_policy_file   = optional(string)
    tags                 = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, r in var.platform_irsa_roles : (
        contains(keys(var.clusters), r.cluster_key) &&
        try(
          length(coalesce(r.role_name, "${var.clusters[r.cluster_key].cluster_name}-${k}")) <= 64 &&
          can(regex("^[0-9A-Za-z+=,.@_-]+$", coalesce(r.role_name, "${var.clusters[r.cluster_key].cluster_name}-${k}"))),
          false
        ) &&
        (r.inline_policy_json == null || can(jsondecode(r.inline_policy_json))) &&
        (r.inline_policy_json == null || r.inline_policy_file == null)
      )
    ])
    error_message = "platform_irsa_roles 不合法：cluster_key 必须存在于 var.clusters；role_name（或 <cluster_name>-<key>）需为 1-64 位合法 IAM Role 名称；inline_policy_json 必须为合法 JSON；inline_policy_json 与 inline_policy_file 互斥。"
  }
}
