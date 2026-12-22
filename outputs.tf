output "clusters" {
  description = "按 clusters map key 索引的 EKS 集群信息"
  value = {
    for k, c in var.clusters : k => {
      cluster_name                = module.eks[k].cluster_name
      cluster_version             = module.eks[k].cluster_version
      cluster_endpoint            = module.eks[k].cluster_endpoint
      oidc_provider_arn           = module.eks[k].oidc_provider_arn
      cluster_autoscaler_role_arn = module.cluster_autoscaler_irsa[k].role_arn
      cluster_admin_role_arn      = module.eks[k].cluster_admin_role_arn
      vpc_id                      = module.vpc[k].vpc_id
    }
  }
}

output "cluster_endpoints" {
  description = "按集群 key 索引的 EKS 控制平面 API Endpoint"
  value       = { for k, c in var.clusters : k => module.eks[k].cluster_endpoint }
}

output "s3_buckets" {
  description = "按 s3_buckets map key 索引的 S3 存储桶信息"
  value = {
    for k, b in var.s3_buckets : k => {
      bucket_name = module.s3[k].bucket_name
      bucket_arn  = module.s3[k].bucket_arn
    }
  }
}

output "rds_instances" {
  description = "按 rds_instances map key 索引的 RDS 实例信息"
  value = {
    for k, r in var.rds_instances : k => {
      identifier             = module.rds[k].identifier
      endpoint               = module.rds[k].endpoint
      address                = module.rds[k].address
      port                   = module.rds[k].port
      db_instance_arn        = module.rds[k].db_instance_arn
      security_group_id      = module.rds[k].security_group_id
      master_user_secret_arn = module.rds[k].master_user_secret_arn
    }
  }
}

output "elasticache_clusters" {
  description = "按 elasticache_clusters map key 索引的 ElastiCache 集群信息"
  value = {
    for k, e in var.elasticache_clusters : k => {
      identifier               = module.elasticache[k].identifier
      primary_endpoint_address = module.elasticache[k].primary_endpoint_address
      reader_endpoint_address  = module.elasticache[k].reader_endpoint_address
      port                     = module.elasticache[k].port
      security_group_id        = module.elasticache[k].security_group_id
      subnet_group_name        = module.elasticache[k].subnet_group_name
      auth_token_secret_arn    = module.elasticache[k].auth_token_secret_arn
    }
  }
}

output "docdb_clusters" {
  description = "按 docdb_clusters map key 索引的 DocumentDB 集群信息"
  value = {
    for k, d in var.docdb_clusters : k => {
      identifier             = module.docdb[k].identifier
      cluster_arn            = module.docdb[k].cluster_arn
      endpoint               = module.docdb[k].endpoint
      address                = module.docdb[k].address
      reader_endpoint        = module.docdb[k].reader_endpoint
      port                   = module.docdb[k].port
      security_group_id      = module.docdb[k].security_group_id
      db_subnet_group_name   = module.docdb[k].db_subnet_group_name
      master_user_secret_arn = module.docdb[k].master_user_secret_arn
    }
  }
}

output "ec2_github_runner" {
  description = "EC2 GitHub Runner 基础设施信息（未启用时为 null）"
  value = var.ec2_github_runner == null ? null : {
    iam_user_name  = module.ec2_github_runner[0].iam_user_name
    iam_user_arn   = module.ec2_github_runner[0].iam_user_arn
    iam_policy_arn = module.ec2_github_runner[0].iam_policy_arn
    secret_name    = module.ec2_github_runner[0].secret_name
    secret_arn     = module.ec2_github_runner[0].secret_arn
    regions        = local.ec2_github_runner_region_outputs
  }
}

output "platform_irsa_roles" {
  description = "按 platform_irsa_roles map key 索引的 IRSA Role 信息"
  value = {
    for k, r in var.platform_irsa_roles : k => {
      role_arn  = module.platform_irsa[k].role_arn
      role_name = module.platform_irsa[k].role_name
    }
  }
}

output "cluster_admin_credentials" {
  description = "按集群 key 索引的集群管理接入凭证（sensitive；用于配置本地 ~/.aws/credentials 与 kubectl）"
  value = {
    for k, c in var.clusters : k => {
      user_name         = module.eks[k].cluster_admin_user_name
      access_key_id     = module.eks[k].cluster_admin_access_key_id
      secret_access_key = module.eks[k].cluster_admin_access_key_secret
      role_arn          = module.eks[k].cluster_admin_role_arn
    }
  }
  sensitive = true
}
