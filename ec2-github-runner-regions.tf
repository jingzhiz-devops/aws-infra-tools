# ============================================================================
# EC2 GitHub Runner 多区域 VPC 实例
# - Terraform 限制：声明了 provider 配置的模块不能与 for_each / count 组合使用，
#   因此这里按 provider.tf 的静态别名逐个声明，用 count 控制是否启用
# - 每个区域是否创建，取决于 var.ec2_github_runner.regions 是否包含该区域 key
# - 区域列表需与 provider.tf 的别名、variables.tf 的 validation、main.tf 的 CIDR 索引同步
# ============================================================================

locals {
  ec2_github_runner_region_outputs = {
    for region, info in {
      "af-south-1"     = try(module.ec2_github_runner_region_af_south_1[0].summary, null)
      "ap-east-1"      = try(module.ec2_github_runner_region_ap_east_1[0].summary, null)
      "ap-northeast-1" = try(module.ec2_github_runner_region_ap_northeast_1[0].summary, null)
      "ap-northeast-2" = try(module.ec2_github_runner_region_ap_northeast_2[0].summary, null)
      "ap-northeast-3" = try(module.ec2_github_runner_region_ap_northeast_3[0].summary, null)
      "ap-south-1"     = try(module.ec2_github_runner_region_ap_south_1[0].summary, null)
      "ap-southeast-1" = try(module.ec2_github_runner_region_ap_southeast_1[0].summary, null)
      "ap-southeast-2" = try(module.ec2_github_runner_region_ap_southeast_2[0].summary, null)
      "ca-central-1"   = try(module.ec2_github_runner_region_ca_central_1[0].summary, null)
      "eu-central-1"   = try(module.ec2_github_runner_region_eu_central_1[0].summary, null)
      "eu-north-1"     = try(module.ec2_github_runner_region_eu_north_1[0].summary, null)
      "eu-west-1"      = try(module.ec2_github_runner_region_eu_west_1[0].summary, null)
      "eu-west-2"      = try(module.ec2_github_runner_region_eu_west_2[0].summary, null)
      "eu-west-3"      = try(module.ec2_github_runner_region_eu_west_3[0].summary, null)
      "sa-east-1"      = try(module.ec2_github_runner_region_sa_east_1[0].summary, null)
      "us-east-1"      = try(module.ec2_github_runner_region_us_east_1[0].summary, null)
      "us-east-2"      = try(module.ec2_github_runner_region_us_east_2[0].summary, null)
      "us-west-1"      = try(module.ec2_github_runner_region_us_west_1[0].summary, null)
      "us-west-2"      = try(module.ec2_github_runner_region_us_west_2[0].summary, null)
    } : region => info if info != null
  }
}

module "ec2_github_runner_region_af_south_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "af-south-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.af_south_1
  }

  region      = "af-south-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["af-south-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["af-south-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_east_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-east-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_east_1
  }

  region      = "ap-east-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-east-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-east-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_northeast_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-northeast-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_northeast_1
  }

  region      = "ap-northeast-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-northeast-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-northeast-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_northeast_2" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-northeast-2") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_northeast_2
  }

  region      = "ap-northeast-2"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-northeast-2"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-northeast-2"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_northeast_3" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-northeast-3") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_northeast_3
  }

  region      = "ap-northeast-3"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-northeast-3"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-northeast-3"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_south_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-south-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_south_1
  }

  region      = "ap-south-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-south-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-south-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_southeast_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-southeast-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_southeast_1
  }

  region      = "ap-southeast-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-southeast-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-southeast-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ap_southeast_2" {
  count  = contains(keys(local.ec2_github_runner_regions), "ap-southeast-2") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ap_southeast_2
  }

  region      = "ap-southeast-2"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ap-southeast-2"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ap-southeast-2"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_ca_central_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "ca-central-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.ca_central_1
  }

  region      = "ca-central-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["ca-central-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["ca-central-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_eu_central_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "eu-central-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.eu_central_1
  }

  region      = "eu-central-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["eu-central-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["eu-central-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_eu_north_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "eu-north-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.eu_north_1
  }

  region      = "eu-north-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["eu-north-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["eu-north-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_eu_west_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "eu-west-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.eu_west_1
  }

  region      = "eu-west-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["eu-west-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["eu-west-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_eu_west_2" {
  count  = contains(keys(local.ec2_github_runner_regions), "eu-west-2") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.eu_west_2
  }

  region      = "eu-west-2"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["eu-west-2"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["eu-west-2"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_eu_west_3" {
  count  = contains(keys(local.ec2_github_runner_regions), "eu-west-3") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.eu_west_3
  }

  region      = "eu-west-3"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["eu-west-3"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["eu-west-3"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_sa_east_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "sa-east-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.sa_east_1
  }

  region      = "sa-east-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["sa-east-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["sa-east-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_us_east_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "us-east-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.us_east_1
  }

  region      = "us-east-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["us-east-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["us-east-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_us_east_2" {
  count  = contains(keys(local.ec2_github_runner_regions), "us-east-2") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.us_east_2
  }

  region      = "us-east-2"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["us-east-2"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["us-east-2"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_us_west_1" {
  count  = contains(keys(local.ec2_github_runner_regions), "us-west-1") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.us_west_1
  }

  region      = "us-west-1"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["us-west-1"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["us-west-1"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}

module "ec2_github_runner_region_us_west_2" {
  count  = contains(keys(local.ec2_github_runner_regions), "us-west-2") ? 1 : 0
  source = "./modules/ec2-github-runner-region"

  providers = {
    aws = aws.us_west_2
  }

  region      = "us-west-2"
  tag_prefix  = local.ec2_github_runner_tag_prefix
  vpc_cidr    = try(local.ec2_github_runner_regions["us-west-2"].vpc_cidr, null)
  subnet_cidr = try(local.ec2_github_runner_regions["us-west-2"].subnet_cidr, null)
  tags        = local.ec2_github_runner_tags
}
