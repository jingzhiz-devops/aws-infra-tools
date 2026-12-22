# AWS EKS Terraform 工程

本仓库使用 Terraform 管理 Amazon EKS 集群及其 VPC、IAM、Security Group、托管节点组、核心 Addon、IRSA，以及可选的数据服务（S3、RDS MySQL/PostgreSQL、ElastiCache Valkey/Redis、DocumentDB）、平台组件 IRSA 与 EC2 GitHub Runner 多区域基础设施，并配套 EKS 版本升级的检查脚本、操作手册及多集群 k8s 应用部署目录。

整体采用「**通用模板 + 环境级配置 + 环境级独立 state**」结构：

- `main.tf` / `variables.tf` / `modules/` 是通用模板，不含任何环境硬编码值；
- `envs/<env>/<region>/terraform.tfvars` 是该环境/区域的 values（`region` + `clusters` map）；单区域环境（如 `dev`）可只用一层 `envs/<env>/`；
- `envs/<env>/<region>/backend.hcl` 指定该环境/区域独立的 S3 state key，plan/apply 只影响单个环境/区域；
- 生产环境按区域细分目录：`envs/prod/jp`（日本 `ap-northeast-1`）、`envs/prod/use1`（美国东部 `us-east-1`）、`envs/prod/usa`（美国 `us-west-2`）；
- 每个环境目录带有 `Makefile`（通用逻辑在 `mk/env.mk`），提供 `make login` / `make plan` / `make apply` 等封装；
- 环境内的多个集群、多个节点组、额外 Addon 均由 map + `for_each` 驱动，新增只需改 tfvars；
- `bootstrap/` 独立管理 Terraform state 桶本身（桶必须先于各环境存在，无法由依赖它的根模块创建），支持 `terraform import` 纳管已有桶；
- 仓库根目录 `Makefile` 提供统一入口（`make plan ENV=prod/jp`），`.github/workflows/` 提供 CI（fmt/validate、plan 预览、apply、destroy）。

## 目录结构

```text
.
├── Makefile                      # 根统一入口：make <target> ENV=<env>（委托到 envs/<env>）
├── .terraform-version            # 固定 Terraform CLI 版本（CI 与本地 tfenv/tenv 共用）
├── bootstrap/                    # Terraform state 桶自举管理（独立 state：aws-eks-terraform-bootstrap.tfstate）
│   ├── backend.tf / backend.hcl  # S3 partial backend（桶 / key / region，state 存在同一桶的独立 key）
│   ├── main.tf                   # S3 state 桶：版本控制 / SSE-S3 / Block Public Access / BucketOwnerEnforced / 强制 HTTPS / prevent_destroy
│   ├── provider.tf / variables.tf / outputs.tf / versions.tf
├── .github/workflows/            # CI：validate / preview / deploy / destroy
├── main.tf                       # 通用编排层：按 clusters / s3_buckets / rds_instances / elasticache_clusters / docdb_clusters / platform_irsa_roles / ec2_github_runner 生成对应模块实例
├── variables.tf                  # region + clusters map + 各数据服务 / platform_irsa_roles / ec2_github_runner schema（含校验）
├── outputs.tf                    # clusters / s3_buckets / rds_instances / elasticache_clusters / docdb_clusters / ec2_github_runner / platform_irsa_roles 输出
├── versions.tf                   # Terraform 与 Provider 版本约束（aws + random）
├── backend.tf                    # S3 partial backend（bucket/key/region 由各环境/区域的 backend.hcl 传入）
├── provider.tf                   # AWS Provider 默认配置 + default_tags，以及 19 个常用区域 alias（供多区域 VPC 使用）
├── ec2-github-runner-regions.tf  # EC2 GitHub Runner 各区域 VPC/subnet/SG 模块（count 按启用区域控制）
├── envs/
│   ├── prod/
│   │   ├── jp/                   # 日本区域（ap-northeast-1 / Tokyo）
│   │   │   ├── Makefile          # make 封装（login/plan/apply/kubeconfig/preflight 等）
│   │   │   ├── terraform.tfvars  # 新建生产集群 prod-jp-cluster（名称全自动派生）
│   │   │   └── backend.hcl       # 独立 state key aws-eks-terraform-jp.tfstate
│   │   ├── use1/                 # 美国东部区域（us-east-1 / N. Virginia）
│   │   │   ├── Makefile          # make 封装（login/plan/apply/kubeconfig/preflight 等）
│   │   │   ├── terraform.tfvars  # 生产集群 prod-use1-cluster + Teleport S3 桶与平台 IRSA（LBC / Teleport）
│   │   │   ├── policies/         # platform_irsa_roles 内联策略 JSON（teleport-irsa.json、aws-load-balancer-controller-iam-policy.json）
│   │   │   └── backend.hcl       # 独立 state key aws-eks-terraform-use1.tfstate
│   │   └── usa/                  # 美国区域（us-west-2 / Oregon）
│   │       ├── Makefile          # make 封装（login/plan/apply/kubeconfig/preflight 等）
│   │       ├── terraform.tfvars  # 既有生产集群 prod-cluster（含遗留名称兼容项）
│   │       └── backend.hcl       # 沿用既有 state key aws-eks-terraform.tfstate
│   └── dev/
│       ├── Makefile              # make 封装（login/plan/apply/kubeconfig/preflight 等）
│       ├── terraform.tfvars      # 新建环境示例（dev-cluster，无任何遗留名称）
│       └── backend.hcl           # Dev 独立 state key
├── mk/
│   └── env.mk                    # 通用 Make 封装逻辑（各环境 Makefile include）
├── modules/
│   ├── vpc/                      # VPC、公共/私有子网、IGW、单 NAT Gateway、路由表
│   ├── security-group/           # Worker Node Security Group
│   ├── iam/                      # 控制平面 Role、Worker Role、Autoscaler Policy（名称可派生可覆盖）
│   ├── eks/                      # 控制平面、OIDC、Launch Template、托管节点组（for_each）、Addon（自动版本）
│   ├── irsa/                     # 通用 IRSA Role（Cluster Autoscaler / 平台组件，支持 inline_policy_json）
│   ├── s3/                       # S3 存储桶（版本控制、加密、Block Public Access、生命周期规则）
│   ├── rds/                      # RDS 实例（MySQL/PostgreSQL）、DB 子网组、安全组、参数组（密码存 Secrets Manager）
│   ├── elasticache/              # ElastiCache Valkey/Redis（私有子网、安全组，TLS auth_token 存 Secrets Manager）
│   ├── docdb/                    # DocumentDB（MongoDB 兼容）集群 + 实例、DB 子网组、安全组（密码存 Secrets Manager）
│   ├── ec2-github-runner/        # EC2 GitHub Runner IAM 用户/策略 + Access Key 存 Secrets Manager
│   └── ec2-github-runner-region/ # EC2 GitHub Runner 单区域 VPC/IGW/公有子网/路由表/安全组（无 provider 块）
├── k8s/
│   ├── README.md                 # 多集群应用部署说明（变量对应集群）
│   ├── Makefile                  # make list/render/apply/delete（CLUSTER=<集群> [APP=<应用>]）
│   ├── k8s-apps.sh               # Helm / Kustomize 渲染与部署脚本
│   ├── apps/                     # 应用公共定义（aws-load-balancer-controller / cert-manager / external-dns / metrics-server / traefik / psmdb-operator / teleport / bytebase / bytebase-ingress / letsencrypt-issuer / sample-application）
│   └── clusters/                 # 按集群的启用清单与覆盖变量（prod-cluster / prod-jp-cluster / prod-use1-cluster / dev-cluster）
├── scripts/
│   ├── preflight.sh              # 升级前只读检查
│   └── postcheck.sh              # 升级后只读验证
├── hack/
│   └── run-nettools.sh           # 网络诊断临时 Pod（netshoot）
└── docs/
    └── EKS_UPGRADE_RUNBOOK.md    # EKS 版本升级操作手册（命令基于 envs/prod/usa）
```

## 环境与集群总览

| 环境目录 | 区域 | state key（backend.hcl） | clusters key / 集群 | CLUSTER_NAME（Makefile）/ k8s 集群目录 |
| --- | --- | --- | --- | --- |
| `envs/dev` | us-west-2 | `aws-eks-terraform-dev.tfstate` | `dev-cluster` | `dev-cluster` |
| `envs/prod/usa` | us-west-2 | `aws-eks-terraform.tfstate`（沿用既有） | `prod-cluster` | `prod-cluster` |
| `envs/prod/jp` | ap-northeast-1 | `aws-eks-terraform-jp.tfstate` | `prod-jp-cluster` | `prod-jp-cluster` |
| `envs/prod/use1` | us-east-1 | `aws-eks-terraform-use1.tfstate` | `prod-use1-cluster` | `prod-use1-cluster` |
| `bootstrap/` | us-east-1 | `aws-eks-terraform-bootstrap.tfstate` | —（管理 state 桶自身） | — |

> 环境目录的 Makefile 与 k8s/clusters/ 目录名以 `CLUSTER_NAME` 对齐；各环境 state 互相独立，切换环境等价于切换 `backend.hcl`。

## 命名规范

- **环境目录**：`envs/dev`（单区域环境）或 `envs/prod/<region-short>`（生产按区域细分），如 `envs/prod/jp`、`envs/prod/usa`；新增生产区域按此模式新建目录即可。
- **集群标识**：`clusters` 的 key 进入 state 地址（`module.eks["<key>"]`），建议与 `cluster_name` 保持一致；k8s 集群目录 `k8s/clusters/<cluster_name>/` 与 `CLUSTER_NAME` 也对齐。
- **新增集群命名**：建议 `<env>-<region-short>-<name>-<id>`（借鉴 tmk-infra 的 stack/集群命名规范，如 `prod-usw2-saas-01`、`prod-apne1-saas-01`），区域短码见下表。
- **既有集群名保持不动**：`prod-cluster`、`prod-jp-cluster`、`dev-cluster` 已绑定 state 与云端资源，不要重命名。
- **全局唯一资源名**：IAM Role / Policy / Instance Profile、Security Group、Launch Template 名称省略时按 `cluster_name` 自动派生；新建集群不要复用其他集群的遗留名称（IAM 是账号级全局资源）。

区域短码表（与 tmk-infra 保持一致，供集群名 / 环境目录命名使用）：

| 区域 | 短码 | 区域 | 短码 |
| --- | --- | --- | --- |
| `ap-northeast-1` | `apne1` | `us-east-1` | `use1` |
| `ap-northeast-2` | `apne2` | `us-east-2` | `use2` |
| `ap-southeast-1` | `apse1` | `us-west-1` | `usw1` |
| `ap-southeast-2` | `apse2` | `us-west-2` | `usw2` |
| `ap-south-1` | `aps1` | `eu-central-1` | `euc1` |
| `eu-west-1` | `euw1` | `eu-north-1` | `eun1` |

## 网段规划

所有 VPC 统一按 `/16` 分配并按环境顺延，保证未来 VPC 对等 / VPN 互通时网段不冲突：

| CIDR | 环境 | 集群 | 说明 |
| --- | --- | --- | --- |
| `10.0.0.0/16` | `envs/prod/usa` | `prod-cluster` | 现有生产 |
| `10.1.0.0/16` | `envs/dev` | `dev-cluster` | 开发环境 |
| `10.2.0.0/16` | `envs/prod/jp` | `prod-jp-cluster` | 生产日本 |
| `10.3.0.0/16` | `envs/prod/use1` | `prod-use1-cluster` | 生产美国东部 |
| `10.4.0.0/16` | — | — | **下一个可用**，新增环境顺延 |

每个 `/16` 内的子网划分规则一致（`main.tf` 的 `locals.cluster_public_subnets` / `cluster_private_subnets` 自动推导）：

- 公共子网：AZ1 `.1.0/24`、AZ2 `.2.0/24`（tfvars 省略 `public_subnet_az*_cidr` 时按 `cidrsubnet(vpc_cidr, 8, 1/2)` 推导；显式填写时变量校验会强制为所在 `/16` 内的规范 `/24` 且互不相同）；
- 私有子网：AZ1 `.32.0/19`、AZ2 `.64.0/19`（tfvars 省略 `private_subnet_az*_cidr` 时按 `cidrsubnet(vpc_cidr, 3, 1/2)` 推导；显式填写时校验强制为所在 `/16` 内的规范 `/19` 且位于 `.32` 之后）；用于 Worker 节点（无公网 IP）与 RDS DB Subnet Group 等数据服务，`.96.0/19` 预留第三 AZ；
- `.3 - .31` 段预留给独立数据服务子网（如需专用子网或 ElastiCache 等）；
- `.128.0/17` 整段预留未来扩展。

> 节点网络默认收敛：Worker 节点部署在私有子网，不分配公网 IP（公有子网 `map_public_ip_on_launch = false`，不再自动分配公网 IP）；与 EKS 控制平面通信走 VPC 内网（`endpoint_private_access = true` + 节点 SG 放行 443），出网（拉镜像、调用 AWS API）经公有子网 AZ1 内的单 NAT Gateway（+ EIP）转发，私有子网路由表默认路由 `0.0.0.0/0` 指向该 NAT。单 NAT 约 $36/月（NAT Gateway + 公网 IPv4），位于单 AZ 为单点；生产高可用可扩展为每 AZ 一个 NAT + 各自私有路由表。

## 模块编排与依赖

根模块按 `clusters` map `for_each` 编排（依赖关系与 `main.tf` 中的 `depends_on` 一致）：

```text
vpc ───────────────┬──→ security-group ─┐
                   ├──→ rds（按 rds_instances，使用 vpc 私有子网 + VPC CIDR 安全组）
                   ├──→ elasticache（按 elasticache_clusters，使用 vpc 私有子网 + VPC CIDR 安全组）
                   ├──→ docdb（按 docdb_clusters，使用 vpc 私有子网 + VPC CIDR 安全组）
                   │                    ├──→ eks ──→ cluster_autoscaler_irsa（OIDC/IRSA）
                   │                    │            └──→ platform_irsa（按 platform_irsa_roles，OIDC/IRSA + 可选 inline policy）
iam ───────────────┘────────────────────┘
s3（按 s3_buckets 独立创建，不依赖集群）
ec2_github_runner（按 ec2_github_runner，独立于集群：IAM 用户/策略 + Secrets Manager 凭据 + 各区域 VPC/公有子网/安全组）

k8s/ 应用层：k8s/clusters/<cluster_name>/ 目录存在即启用（cert-manager、external-dns、metrics-server、traefik、sample-application 等），依赖 kubeconfig 与 IRSA
```

部署顺序：VPC / Security Group / IAM → EKS 控制平面 + 节点组 + Addon → IRSA（Cluster Autoscaler / platform_irsa_roles）；S3 与 ec2_github_runner 可独立创建；RDS / ElastiCache / DocumentDB 依赖 VPC 私有子网，可与集群并行创建。k8s 应用在集群就绪后通过 `make k8s-apply` 部署。

## 前置条件

- Terraform >= 1.11.0, < 2.0.0（S3 原生状态锁 `use_lockfile` 需要 >= 1.11）；仓库根 `.terraform-version` 固定 CI 使用的版本（当前 1.17.3），本地建议用 tfenv/tenv 对齐
- GNU Make（环境目录 Makefile 封装；可选，不使用 make 时可直接执行 terraform 命令）
- AWS Provider `~> 6.0` 与 Random Provider `~> 3.0`（由 `terraform init` 自动安装并生成 `.terraform.lock.hcl`，请提交 lock 文件）；`provider.tf` 除默认 provider 外还声明了 19 个常用区域 alias（供 EC2 GitHub Runner 多区域 VPC 使用：Terraform 限制子模块内不能自带 provider 配置与 `for_each` 组合，因此改为根级静态 alias）
- AWS CLI v2（用于升级脚本）
- `kubectl`（用于集群检查；建议同时安装 `kubent` 或 `pluto` 做废弃 API 检查）
- 具备访问现有 S3 backend 的 AWS 凭证，并对 state 对象及锁文件 `<key>.tflock` 拥有 `s3:GetObject` / `s3:PutObject` / `s3:DeleteObject` 权限；建议 S3 bucket 开启版本控制
- **全新 AWS 账号首次使用**：S3 backend 桶必须先于各环境存在（Terraform 无法用依赖它的 state 自举创建）。本仓库在 `bootstrap/` 中用独立 Terraform 配置管理 state 桶（当前桶 `aws-infra-tools-tfstate-632054408870`，位于 us-east-1，开启版本控制 / SSE-S3 / Block Public Access / BucketOwnerEnforced / 强制 HTTPS，并设 `prevent_destroy = true`）；新账号首次引导时先手工建桶，再按下方「State 桶管理（bootstrap/）」执行 `init` + `import` 纳管

## State 桶管理（bootstrap/）

各环境 `backend.hcl` 依赖的 S3 state 桶必须先于 state 存在，因此单独放在 `bootstrap/` 用独立 state 管理。bootstrap 自身的 state 存放在同一个桶的 `aws-eks-terraform-bootstrap.tfstate`（`use_lockfile` 原生锁），桶资源带 `prevent_destroy = true` 防止误删：

| 资源 | 配置 |
| --- | --- |
| `aws_s3_bucket.state` | 桶本体 + 标签（Project / Purpose），`prevent_destroy = true` |
| `aws_s3_bucket_versioning.state` | 版本控制 Enabled |
| `aws_s3_bucket_server_side_encryption_configuration.state` | SSE-S3 默认加密（AES256） |
| `aws_s3_bucket_public_access_block.state` | 四项阻止公共访问全开 |
| `aws_s3_bucket_ownership_controls.state` | BucketOwnerEnforced（禁用 ACL） |
| `aws_s3_bucket_policy.state` | 拒绝非 HTTPS 请求（`aws:SecureTransport = false`） |

```bash
cd bootstrap
terraform init -backend-config=backend.hcl
terraform validate
terraform plan        # 已纳管后应输出 No changes
```

当前桶（`aws-infra-tools-tfstate-632054408870`）是先用 AWS CLI 创建、再用 `terraform import` 纳管的（每个资源 import ID 均为桶名，导入后 `terraform plan` 无变更）：

```bash
for r in aws_s3_bucket.state aws_s3_bucket_versioning.state \
  aws_s3_bucket_server_side_encryption_configuration.state \
  aws_s3_bucket_public_access_block.state \
  aws_s3_bucket_ownership_controls.state aws_s3_bucket_policy.state; do
  terraform import "$r" aws-infra-tools-tfstate-632054408870
done
```

> 全新账号首次引导：先手工创建桶（或由管理员预先提供），修改 `bootstrap/backend.hcl` 与 `bootstrap/variables.tf` 的默认桶名 / 区域后，再执行 `terraform init -backend-config=backend.hcl` 与上面的 import 流程。

## 常用命令

每个环境目录都带有 `Makefile`（通用逻辑在 `mk/env.mk`），会自动带上该环境的 `backend.hcl` 与 `terraform.tfvars`，无需手工拼接路径与参数。

仓库根目录提供统一入口（参数化 `ENV`，无需 cd 到环境目录）：

```bash
make list                      # 列出全部环境（dev / prod/usa / prod/jp / prod/use1）
make help ENV=prod/jp          # 查看指定环境的全部命令
make plan ENV=prod/usa         # 等价于 make -C envs/prod/usa plan
make apply ENV=prod/usa        # 等价于 make -C envs/prod/usa apply
```

也可以进入环境目录执行：

```bash
# 在环境目录内执行（或仓库根目录 make -C <环境目录> <target>）
cd envs/prod/usa

make login        # 检查 AWS 身份；SSO 用户：make login SSO_LOGIN=1 AWS_PROFILE=<profile>
make plan         # 初始化本环境 state + plan，计划写入 envs/prod/usa/tfplan
make apply        # 应用 tfplan（需先 make plan）
make output       # 查看 outputs
make kubeconfig   # 更新 kubectl kubeconfig（aws eks update-kubeconfig）
make preflight    # 升级前检查（postcheck 为升级后验证）
make help         # 查看全部命令（init / fmt / fmt-check / validate / destroy 等）

# 切换环境时到对应目录执行即可，例如：
cd envs/prod/jp   # make login / make plan / make apply ...
cd envs/dev       # make login / make plan / make apply ...
```

> `make plan` 会把计划保存到该环境的 `tfplan`，`make apply` 只应用这份已审阅的计划；`make validate` / `make plan` / `make apply` / `make output` 都会先按本环境 `backend.hcl` 执行 `terraform init -reconfigure`；`make destroy` 需输入环境名确认。`preflight` / `postcheck` 需先 `make kubeconfig`。

等价的原生命令（不使用 make 时）：

```bash
# === 生产环境 - 美国（usa，沿用既有 state） ===
terraform init -reconfigure -backend-config=envs/prod/usa/backend.hcl
terraform fmt -check -recursive
terraform validate
terraform plan -var-file=envs/prod/usa/terraform.tfvars -out=envs/prod/usa/tfplan
terraform apply envs/prod/usa/tfplan

# === 生产环境 - 日本（jp，独立 state，新集群） ===
terraform init -reconfigure -backend-config=envs/prod/jp/backend.hcl
terraform plan -var-file=envs/prod/jp/terraform.tfvars -out=envs/prod/jp/tfplan
terraform apply envs/prod/jp/tfplan

# === Dev 环境（独立 state） ===
terraform init -reconfigure -backend-config=envs/dev/backend.hcl
terraform plan -var-file=envs/dev/terraform.tfvars -out=envs/dev/tfplan
terraform apply envs/dev/tfplan
```

> 切换环境时务必带上对应 `-backend-config` 重新 init（或按环境拆分工作副本），避免误操作其他环境的 state。

### 登录 EKS 集群（kubectl）

EKS 的认证映射（Access Entry / `aws-auth`）主体必须是 IAM Role 或 IAM User；new AWS experience 默认登录身份是账号 root（`arn:aws:iam::<account>:root`），既不能直接映射进 EKS Access Entry，也不能调用 `sts:AssumeRole`（会报 `Roles may not be assumed by root accounts`）。因此集群管理访问按「IAM Role + EKS Access Entry + 专用接入 IAM User」设计：

- tfvars 中配置 `admin_role_name` 后，Terraform 创建该 IAM Role（信任策略默认允许本账号 `sts:AssumeRole`，可用 `admin_assume_role_principals` 收敛来源）、对应 EKS Access Entry 与 cluster 级 `AmazonEKSClusterAdminPolicy`；
- 配置 `admin_user_name` 后，Terraform 额外创建接入用 IAM User（内联策略仅允许 `sts:AssumeRole` 到该 Role 与 `eks:DescribeCluster`）及其 Access Key（存入 state，敏感）；
- `make kubeconfig` 使用该 IAM User 的 profile 写入 kubeconfig（带 `--role-arn`），`kubectl` 调用时由 `aws eks get-token` 先 AssumeRole 再换取集群 token。

```bash
# 以 use1 为例（envs/prod/use1/Makefile 已内置 AWS_PROFILE=aws-infra-tools / KUBECTL_PROFILE=prod-use1-kubectl / EKS_ADMIN_ROLE_ARN）
cd envs/prod/use1

# 1) 将接入 IAM User 的 Access Key 写入本地 ~/.aws/credentials（profile: prod-use1-kubectl）
terraform output -json cluster_admin_credentials

# 2) 生成 kubeconfig（使用 AWS_PROFILE=prod-use1-kubectl + --role-arn）
make kubeconfig
kubectl get nodes -o wide
kubectl get pods -A

# 等价原生命令
aws --profile prod-use1-kubectl eks update-kubeconfig \
  --name prod-use1-cluster --region us-east-1 \
  --role-arn arn:aws:iam::632054408870:role/prod-use1-cluster-admin
```

`~/.aws/credentials` 示例：

```ini
[prod-use1-kubectl]
aws_access_key_id = <access_key_id>
aws_secret_access_key = <secret_access_key>
```

> 该 IAM User 仅作为 root 无法 AssumeRole 时的登录入口（长期凭证，请保存在本地或 Secrets Manager，勿提交仓库）；后续如接入 SSO / 团队成员，可将其 ARN 加入管理 Role 的 `admin_assume_role_principals` 信任策略并停用该用户。

## 多集群配置（clusters map）

`clusters` 的 key 是集群标识（进入 state 地址，如 `module.eks["prod-cluster"]`），每个集群可独立配置：

| 配置项 | 说明 |
| --- | --- |
| `cluster_name` / `env` / `type` | 基础标识与标签 |
| `cluster_version` | 控制平面 Kubernetes 版本（如 `1.35`） |
| `node_ami_version` | 节点 AMI 使用的 K8s 版本；省略/null 跟随 `cluster_version`，用于**分阶段升级** |
| `vpc_cni_version` / `kube_proxy_version` / `coredns_version` | 核心 Addon 版本；省略/null 时自动解析与 `cluster_version` 兼容的最新版本 |
| `extra_addons` | 额外托管 Addon map（如 `{ "aws-ebs-csi-driver" = {} }`），`{}` 自动解析最新兼容版本 |
| `cluster_log_types` / `kms_key_arn` / `endpoint_*` | 控制平面日志、Secrets KMS、API Endpoint 访问策略 |
| `vpc_cidr` / `public_subnet_az*_cidr` / `private_subnet_az*_cidr` | 独立 VPC 网段；公共子网（/24）与私有子网（/19）省略时按 `.1/.2` 与 `.32/.64` 自动推导 |
| `master_role_name` 等 6 个名称字段 | 全局唯一资源命名；省略时按 `cluster_name` 自动派生（IAM / SG / Launch Template / Node Group 均互不冲突），兼容既有资源时可显式覆盖 |
| `admin_role_name` / `admin_assume_role_principals` / `admin_user_name` | 集群管理访问：创建 IAM Role + EKS Access Entry（cluster 级 `AmazonEKSClusterAdminPolicy`）与接入 IAM User；默认信任本账号 AssumeRole，省略 `admin_role_name` 不创建，`admin_user_name` 需配合 `admin_role_name` |
| `node_groups` | 托管节点组 map：`instance_size`、`desired_size`、`min_size`、`max_size`、`volume_size`、`max_unavailable`、`ami_id`、`capacity_type`（ON_DEMAND/SPOT）、`labels`、`taints`、`launch_template_name`、`node_group_name` |

### 新建一套集群

在对应环境/区域的 `terraform.tfvars` 的 `clusters` 中追加一个 key（可参考 [envs/dev/terraform.tfvars](envs/dev/terraform.tfvars) 或 [envs/prod/jp/terraform.tfvars](envs/prod/jp/terraform.tfvars)），所有全局唯一名称自动按 `cluster_name` 派生，无需额外指定；然后按常用命令执行 `plan/apply`。新建集群检查清单：

1. 按「命名规范」确定 `cluster_name`（如 `prod-usw2-saas-01`），并保证 `clusters` key 与之一致；
2. 按「网段规划」顺延分配下一个 `10.x.0.0/16`，公共子网与私有子网均可省略（按 `.1/.2` 与 `.32/.64` 自动推导）；
3. 按需在 `k8s/clusters/<cluster_name>/` 下创建目录并放入要启用的应用；
4. 在对应环境目录执行 `make plan` / `make apply`（或 CI preview / deploy，无需改 workflow）。

> 新增一个区域的生产环境时，按 `envs/prod/<region>/` 模式新建目录（如 `envs/prod/eu/`）：`backend.hcl` 使用独立 state key，`terraform.tfvars` 配置该区域 `region`、不重叠的 `vpc_cidr` 与集群参数即可（参考 `envs/prod/jp/`）。

### 新增节点组 / Addon

在 tfvars 中追加 map 项即可，无需改任何模板代码：

```hcl
node_groups = {
  "spot" = {
    instance_size = "t3.medium"
    capacity_type = "SPOT"
    desired_size  = 1
    min_size      = 0
    max_size      = 3
    labels        = { workload = "batch" }
    taints        = [{ key = "spot", value = "true", effect = "NO_SCHEDULE" }]
  }
}
```

## S3 存储桶（s3_buckets）

根模块提供 `s3_buckets` map（默认空），每个 key 通过 `module.s3["<key>"]` 创建一个 S3 桶，由 `modules/s3` 统一管理版本控制、默认加密（AES256 或 KMS）、Block Public Access、BucketOwnerEnforced 与可选生命周期规则。

| 配置项 | 说明 |
| --- | --- |
| `bucket_name` | 实际桶名（全局唯一，小写 3-63）；省略时自动生成 `<key>-<account_id>` |
| `env` / `type` / `cluster_name` | 标签归类，可关联到某个集群；共享桶保持默认即可 |
| `versioning_enabled` / `force_destroy` | 版本控制（默认开）、删除保护（默认 false） |
| `kms_key_arn` | 省略用 SSE-S3（AES256）；提供 KMS Key ARN 时用 SSE-KMS |
| `block_public_access` | 是否阻止所有公共访问（默认 true） |
| `lifecycle_rules` | 列表：`id`、`prefix`、`expiration_days`、`noncurrent_expiration_days`、`abort_incomplete_multipart_upload_days` |
| `tags` | 附加标签 |

各环境 `terraform.tfvars` 末尾已有注释示例，取消注释即可创建：

```hcl
s3_buckets = {
  "dev-data" = {
    env          = "Dev"
    type         = "Development"
    cluster_name = "dev-cluster"
    lifecycle_rules = [
      { id = "expire-tmp", prefix = "tmp/", expiration_days = 30 }
    ]
  }
}
```

输出：`terraform output s3_buckets` 返回每个桶的 `bucket_name` 与 `bucket_arn`。

## RDS 数据库（rds_instances）

根模块提供 `rds_instances` map（默认空），每个 key 通过 `module.rds["<key>"]` 创建一个 RDS 实例（配置项与约定借鉴 tmk-infra `pkg/aws/rds`）：

- 实例部署在所属集群 VPC 的私有子网（`.32.0/19`、`.64.0/19`，跨 AZ 组成 DB Subnet Group）中；
- 每个实例独立安全组：仅放行数据库端口来自 VPC 网段与 `allowed_cidr_blocks` 的访问，出站全通；
- 主用户密码由 AWS 托管并存入 Secrets Manager（`manage_master_user_password`），state 中不保存明文密码；
- 默认开启存储加密（AWS 托管 RDS 密钥，可用 `kms_key_arn` 指定 KMS），默认关闭公网访问与自动小版本升级。

| 配置项 | 说明 |
| --- | --- |
| `cluster_key` | 必填，所属集群在 `clusters` 中的 key（决定 VPC / 私有子网 / 标签） |
| `identifier` | 实例标识符（区域唯一）；省略时等于 map key；命名建议 `<engine>-<env>-<region-short>-<name>`，如 `pg-prod-usw2-saas` |
| `engine` / `engine_version` | `postgres`（默认）或 `mysql`；版本如 `17.6`、`8.4.8`，省略用 AWS 默认版本 |
| `instance_class` / `port` | 规格（默认 `db.t4g.small`）；端口省略按引擎默认（MySQL 3306 / PostgreSQL 5432） |
| `allocated_storage` / `max_allocated_storage` / `storage_type` / `iops` | 存储（默认 20GB / gp3，可设自动扩容上限与 IOPS） |
| `storage_encrypted` / `kms_key_arn` | 存储加密（默认开启）与自定义 KMS Key |
| `username` / `db_name` | 必填主用户名；可选初始数据库名 |
| `backup_retention_period` / `backup_window` / `maintenance_window` | 备份保留天数（默认 0 关闭，1-35 开启）、备份窗口、维护窗口（UTC） |
| `multi_az` / `publicly_accessible` | 多可用区（生产建议 true）、公网访问（默认 false） |
| `auto_minor_version_upgrade` / `apply_immediately` | 自动小版本升级（默认 false）、立即应用变更（默认 false，在维护窗口应用） |
| `deletion_protection` / `skip_final_snapshot` / `final_snapshot_identifier` | 删除保护；删除时是否跳过最终快照（默认 false，生产建议 false，开发可 true）；最终快照名（默认 `<identifier>-final-snapshot`） |
| `parameter_group_family` / `parameter_group_parameters` | 参数组族（省略由 engine + engine_version 推导，如 `postgres17` / `mysql8.4`）与自定义参数（非空时创建独立参数组） |
| `allowed_cidr_blocks` / `vpc_security_group_ids` | 额外放行的来源 CIDR（默认只放行 VPC 网段）、额外安全组 |
| `tags` | 附加标签 |

各环境 `terraform.tfvars` 末尾已有注释示例（开发环境单实例 / 生产 Multi-AZ + 删除保护），取消注释即可创建：

```hcl
rds_instances = {
  "pg-dev-usw2-app" = {
    cluster_key       = "dev-cluster"
    engine            = "postgres"
    engine_version    = "17.6"
    instance_class    = "db.t4g.small"
    allocated_storage = 20
    username          = "app"
    db_name           = "app"
    backup_retention_period = 0
    skip_final_snapshot     = true
  }
}
```

生产示例要点：`multi_az = true`、`backup_retention_period = 7`、`deletion_protection = true`、`skip_final_snapshot = false`（删除时保留最终快照）；跨 VPC 访问通过 `allowed_cidr_blocks` 按网段规划放行（如 `10.3.0.0/16`）。

输出与获取密码：

```bash
terraform output rds_instances   # 返回 identifier / endpoint / address / port / db_instance_arn / security_group_id / master_user_secret_arn

# 主用户密码在 AWS Secrets Manager，按需读取（ARN 来自 output）
SECRET_ARN=$(terraform output -json rds_instances | jq -r '.["pg-dev-usw2-app"].master_user_secret_arn')
aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" --query SecretString --output text
```

## ElastiCache（elasticache_clusters）

根模块提供 `elasticache_clusters` map（默认空），每个 key 通过 `module.elasticache["<key>"]` 创建一个 ElastiCache 集群（Valkey / Redis，配置项与约定借鉴 tmk-infra `pkg/aws/elasticache`）：

- 部署在所属集群 VPC 的私有子网（`.32.0/19`、`.64.0/19` 跨 AZ 子网组）中；
- 每个集群独立安全组：仅放行缓存端口来自 VPC 网段与 `allowed_cidr_blocks` 的访问，出站全通；
- 开启 `transit_encryption_enabled` 时自动生成 auth_token（存 Secrets Manager，JSON 字段 `username` / `password`），state 中不保存明文；
- 默认 `engine = valkey`、`engine_version = 8.0`、`node_type = cache.t4g.small`、2 节点 + 自动故障转移 + Multi-AZ。

| 配置项 | 说明 |
| --- | --- |
| `cluster_key` | 必填，所属集群在 `clusters` 中的 key（决定 VPC / 私有子网 / 标签） |
| `identifier` | 集群标识符（区域唯一，最长 40 位）；省略时等于 map key；命名建议 `valkey-<env>-<region-short>-<name>` |
| `engine` / `engine_version` | `valkey`（默认）或 `redis`；版本默认 `8.0` |
| `node_type` / `num_cache_clusters` / `port` | 节点规格（默认 `cache.t4g.small`）、节点数 1-6（默认 2）、端口（默认 6379） |
| `transit_encryption_enabled` / `at_rest_encryption_enabled` / `kms_key_id` | 传输中 TLS（默认 false，开启后自动生成 auth_token）、静态加密（省略时跟随 TLS，与 tmk-infra 一致）、KMS Key |
| `automatic_failover_enabled` / `multi_az_enabled` | 自动故障转移与 Multi-AZ（默认 true；约束：节点数 < 2 时两者必须关闭，开启 multi_az 必须开启 failover） |
| `auto_minor_version_upgrade` / `apply_immediately` | 自动小版本升级（默认 true）、立即应用变更（默认 false） |
| `maintenance_window` / `snapshot_retention_limit` / `snapshot_window` | 维护窗口、快照保留天数 0-35（省略用 AWS 默认）、快照窗口（UTC） |
| `allowed_cidr_blocks` / `vpc_security_group_ids` / `tags` | 额外放行的来源 CIDR、额外安全组、附加标签 |

开发环境示例（单节点，需关闭 HA）：

```hcl
elasticache_clusters = {
  "valkey-dev-usw2-cache" = {
    cluster_key                = "dev-cluster"
    engine                     = "valkey"
    engine_version             = "8.0"
    node_type                  = "cache.t4g.micro"
    num_cache_clusters         = 1
    automatic_failover_enabled = false
    multi_az_enabled           = false
    snapshot_retention_limit   = 0
  }
}
```

输出（`terraform output elasticache_clusters`）：`identifier` / `primary_endpoint_address` / `reader_endpoint_address` / `port` / `security_group_id` / `subnet_group_name` / `auth_token_secret_arn`（TLS 关闭时为 null）。

## DocumentDB（docdb_clusters）

根模块提供 `docdb_clusters` map（默认空），每个 key 通过 `module.docdb["<key>"]` 创建一个 DocumentDB（MongoDB 兼容）集群（配置项与约定借鉴 tmk-infra `pkg/aws/docdb`）：

- 部署在所属集群 VPC 的私有子网中，每个集群独立安全组（仅 VPC 网段与 `allowed_cidr_blocks`）；
- 集群与 `instance_count` 个实例（多实例时命名 `<identifier>-<idx>`）一起创建；
- 主用户密码由 AWS 托管并存入 Secrets Manager（`manage_master_user_password`），state 中不保存明文；
- 默认开启存储加密（AWS 托管密钥，可用 `kms_key_arn` 指定 KMS）。

| 配置项 | 说明 |
| --- | --- |
| `cluster_key` | 必填，所属集群在 `clusters` 中的 key |
| `identifier` | 集群标识符（区域唯一，1-63 位）；省略时等于 map key；命名建议 `docdb-<env>-<region-short>-<name>` |
| `engine_version` / `instance_class` / `instance_count` | 引擎版本（如 `8.0.0`，省略用 AWS 默认）、实例规格（默认 `db.t4g.medium`）、实例数 1-16（默认 1，生产建议 ≥ 2） |
| `master_username` / `port` | 必填主用户名；监听端口（1150-65535，默认 27017） |
| `backup_retention_period` / `preferred_backup_window` / `preferred_maintenance_window` | 备份保留 0-35 天（默认 0 关闭）、备份/维护窗口（UTC） |
| `deletion_protection` / `skip_final_snapshot` / `final_snapshot_identifier` | 删除保护、是否跳过最终快照（默认 false）、最终快照名（默认 `<identifier>-final-snapshot`） |
| `storage_encrypted` / `kms_key_arn` / `apply_immediately` | 存储加密（默认 true）与 KMS Key、立即应用变更（默认 false） |
| `enabled_cloudwatch_logs_exports` | 导出到 CloudWatch Logs 的日志类型：`audit`、`profiler`、`error` |
| `db_cluster_parameter_group_name` / `parameter_group_family` / `parameter_group_parameters` | 参数组相关；自定义参数时需提供 `parameter_group_family` 或 `engine_version` 以推导参数组族 |
| `allowed_cidr_blocks` / `vpc_security_group_ids` / `tags` | 额外放行的来源 CIDR、额外安全组、附加标签 |

生产示例（多实例 + 自动备份 + 删除保护）：

```hcl
docdb_clusters = {
  "docdb-prod-usw2-saas" = {
    cluster_key                  = "prod-cluster"
    engine_version               = "8.0.0"
    master_username              = "root"
    instance_class               = "db.t4g.medium"
    instance_count               = 2
    backup_retention_period      = 7
    preferred_backup_window      = "03:00-04:00"
    preferred_maintenance_window = "sun:04:00-sun:05:00"
    deletion_protection          = true
    skip_final_snapshot          = false
    storage_encrypted            = true
    apply_immediately            = false
  }
}
```

> 说明：AWS Provider v6 的 `aws_docdb_cluster` 不支持 `master_user_secret_kms_key_id` 参数（已从变量中省略，主用户 Secret 使用 AWS 托管密钥）。

输出（`terraform output docdb_clusters`）：`identifier` / `cluster_arn` / `endpoint` / `address` / `reader_endpoint` / `port` / `security_group_id` / `db_subnet_group_name` / `master_user_secret_arn`。

读取主用户密码：

```bash
SECRET_ARN=$(terraform output -json docdb_clusters | jq -r '.["docdb-prod-usw2-saas"].master_user_secret_arn')
aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" --query SecretString --output text
```

## EC2 GitHub Runner 基础设施（ec2_github_runner）

根模块提供单个对象变量 `ec2_github_runner`（默认 `null` 不创建），参考 tmk-infra `pkg/aws/ec2-github-runner`：

- 创建 IAM 用户（默认 `ec2-github-runner`，path `/system/ec2-github-runner/`）与最小权限 Policy（限制实例类型、`aws:RequestTag/ManagedBy=<tag_prefix>`、`aws:RequestedRegion` 等 5 条语句，与 tmk-infra 一致）；
- Access Key 存入 Secrets Manager（名称 `<tag_prefix>/credentials-<random_hex>`，JSON 字段 `access_key_id` / `secret_access_key`）；
- `regions` 的每个 key 在对应区域创建一套最小 VPC（默认 `10.255.<index>.0/24`、公有子网 `10.255.<index>.0/26`、IGW、路由表、仅 egress 的安全组；tags 含 `ManagedBy=<tag_prefix>`，与 GitHub Action 的 RunInstances 条件匹配）。

| 配置项 | 说明 |
| --- | --- |
| `tag_prefix` / `iam_user_name` / `iam_path` / `policy_name` | 标签前缀与 IAM 资源名称（默认 `ec2-github-runner` 等） |
| `allowed_instance_types` | 允许创建的实例类型通配符列表（默认 `t3.*`、`t3a.*`、`t4g.*`、`m5.*`、`m5a.*`、`m6g.*`、`c5.*`、`c5a.*`、`c6g.*`） |
| `allowed_regions` | IAM Policy 允许的区域；省略默认取 `regions` 的 key，显式指定时必须是 `regions` 的子集 |
| `regions` | 区域名 → `{ vpc_cidr, subnet_cidr }`（均可省略；自定义时 `vpc_cidr` 必须为 `/24`、`subnet_cidr` 必须为 `/26`） |
| `tags` | 附加标签 |

支持的 19 个区域及其默认 VPC 索引（与 tmk-infra 一致，`provider.tf` alias / `ec2-github-runner-regions.tf` 与此同步）：

| 区域 | 索引 | 默认 VPC CIDR | 区域 | 索引 | 默认 VPC CIDR |
| --- | --- | --- | --- | --- | --- |
| `us-east-1` | 0 | `10.255.0.0/24` | `ap-northeast-2` | 12 | `10.255.12.0/24` |
| `eu-central-1` | 1 | `10.255.1.0/24` | `ap-east-1` | 13 | `10.255.13.0/24` |
| `ap-northeast-1` | 2 | `10.255.2.0/24` | `af-south-1` | 16 | `10.255.16.0/24` |
| `ap-southeast-1` | 3 | `10.255.3.0/24` | `ap-southeast-2` | 17 | `10.255.17.0/24` |
| `us-east-2` | 4 | `10.255.4.0/24` | `ap-south-1` | 18 | `10.255.18.0/24` |
| `us-west-1` | 5 | `10.255.5.0/24` | `ca-central-1` | 19 | `10.255.19.0/24` |
| `us-west-2` | 6 | `10.255.6.0/24` | `eu-north-1` | 20 | `10.255.20.0/24` |
| `sa-east-1` | 7 | `10.255.7.0/24` | `ap-northeast-3` | 21 | `10.255.21.0/24` |
| `eu-west-1` | 8 | `10.255.8.0/24` | `eu-west-2` | 9 | `10.255.9.0/24` |
| `eu-west-3` | 10 | `10.255.10.0/24` | | | |

启用示例：

```hcl
ec2_github_runner = {
  tag_prefix = "ec2-github-runner"
  regions = {
    "us-east-1"      = {}
    "us-west-2"      = {}
    "ap-northeast-1" = {}
  }
}
```

输出（`terraform output ec2_github_runner`）：`iam_user_name` / `iam_user_arn` / `iam_policy_arn` / `secret_name` / `secret_arn` / `regions`（各区域 `vpc_id` / `vpc_cidr` / `subnet_id` / `subnet_cidr` / `security_group_id`）；未启用时为 `null`。

```bash
# 在 GitHub Actions 中获取 runner 凭证（存入 GitHub Secrets）
SECRET_NAME=$(terraform output -json ec2_github_runner | jq -r .secret_name)
aws secretsmanager get-secret-value --secret-id "$SECRET_NAME" --query SecretString --output text | jq .
```

## 平台组件 IRSA（platform_irsa_roles）

根模块提供 `platform_irsa_roles` map（默认空），每个 key 通过 `module.platform_irsa["<key>"]` 创建独立 IRSA Role（扩展自 `modules/irsa`，新增 `inline_policy_json` / `inline_policy_file` 支持）：

| 配置项 | 说明 |
| --- | --- |
| `cluster_key` | 必填，所属集群在 `clusters` 中的 key（决定 OIDC Provider） |
| `namespace` / `service_account_name` | 必填，受信任的 K8s ServiceAccount |
| `role_name` | 省略时自动生成 `<cluster_name>-<key>`（截断至 64 字符） |
| `policy_arns` | 附加的托管 Policy ARN 列表 |
| `inline_policy_json` | 内联 Policy JSON（合法 JSON 字符串），适合最小权限场景；与 `inline_policy_file` 互斥 |
| `inline_policy_file` | 内联 Policy JSON 文件路径（相对仓库根目录，`file()` 读取），适合大段策略（如 LBC 官方策略），tfvars 不支持函数无需 `jsonencode` |
| `tags` | 附加标签 |

Bytebase 示例（仅允许读取 RDS 主用户 Secret，配合 k8s 中的 Bytebase 应用）：

```hcl
platform_irsa_roles = {
  "bytebase" = {
    cluster_key          = "prod-cluster"
    namespace            = "bytebase"
    service_account_name = "bytebase"
    inline_policy_json = jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Sid      = "GetSecretValue"
          Effect   = "Allow"
          Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
          Resource = "<rds_instances 输出的 master_user_secret_arn>"
        }
      ]
    })
  }
}
```

Teleport 示例（DynamoDB 两表 + S3 会话录屏桶权限）完整内联策略与部署步骤见 [k8s/README.md](k8s/README.md) 的 Teleport 章节。

输出（`terraform output platform_irsa_roles`）：按 key 返回 `role_arn` / `role_name`，供 K8s ServiceAccount 注解 `eks.amazonaws.com/role-arn` 使用。

## K8s 多集群应用部署（k8s/）

`k8s/` 采用「公共应用定义 + 集群变量目录」结构，支持多个 EKS 集群下按集群部署不同系统应用（cert-manager、external-dns、metrics-server、traefik，以及按需启用的 aws-load-balancer-controller、psmdb-operator、teleport、bytebase、bytebase-ingress、letsencrypt-issuer 等，chart 版本与基线 values 参考 tmk-infra `pkg/aws/platform`）与差异化配置，详见 [k8s/README.md](k8s/README.md)：

- `CLUSTER` 变量对应 `k8s/clusters/<cluster>/`（目录名 = Terraform 的 `cluster_name`）；
- 集群目录下的应用子目录存在即启用：Helm 应用放 `values.yaml`（覆盖 `k8s/apps/<app>/values.yaml` 公共基线），Kustomize 应用放 `kustomization.yaml`；
- 环境目录的 Makefile 已集成 `make k8s-list` / `make k8s-render` / `make k8s-apply [APP=xxx]`（自动带入该环境的 `CLUSTER_NAME`），直接执行 `make -C k8s list/render/apply/delete CLUSTER=<集群> [APP=<应用>]` 亦可；
- `prod-use1-cluster`（use1）已启用 aws-load-balancer-controller、cert-manager、external-dns（Cloudflare）、letsencrypt-issuer（Cloudflare DNS-01）、metrics-server、traefik、teleport（`teleport.yaoyaoji.org`）；external-dns 与 ClusterIssuer 所需的 `cloudflare-api-token` Secret 按 k8s/README.md 的 Cloudflare DNS 章节创建。

### 集群版本升级（分阶段）

- `cluster_version`：控制平面版本；
- `node_ami_version`：节点 AMI 版本。可将升级拆成两步：先固定 `node_ami_version = "<旧版本>"` 只升级控制平面与 Addon，再更新 `node_ami_version`（或删除跟随）滚动节点；
- Addon 版本省略时自动跟随 `cluster_version` 解析最新兼容版本；如需锁定/回滚，显式填写版本号；
- 完整步骤见 [docs/EKS_UPGRADE_RUNBOOK.md](docs/EKS_UPGRADE_RUNBOOK.md)，注意 `-target` 地址需带集群 key，例如 `module.eks["prod-cluster"].aws_eks_addon.this["coredns"]`。

## CI/CD（GitHub Actions）

`.github/workflows/` 提供四个工作流（风格与 tmk-infra 对齐：白名单用户校验 + 按目标并发锁 + 插件缓存）：

| 工作流 | 触发 | 说明 |
| --- | --- | --- |
| `validate.yaml` | PR / push main | `terraform fmt -check -recursive` + `init -backend=false` + `validate`，无需 AWS 凭证 |
| `preview.yaml` | 手动（任意分支） | 只读 plan 预览；输入 `env`（如 `prod/jp`） |
| `deploy.yaml` | 手动（仅 main） | 同一 job 内 `make plan` → `make apply`（应用已保存的 tfplan，避免漂移） |
| `destroy.yaml` | 手动（仅 main） | 需输入 `confirm` 与环境目录完全一致；`make destroy FORCE=1` 非交互执行 |

仓库需配置：

- **Variables**：`DEPLOY_ALLOWED_USERS`（preview / deploy 白名单）、`DESTROY_ALLOWED_USERS`（destroy 白名单），逗号分隔的 GitHub 用户名；
- **Secrets**：`AWS_ACCESS_KEY_ID`、`AWS_SECRET_ACCESS_KEY`（需具备 state bucket 读写与目标资源配置权限；`aws-region` 固定 `us-west-2` 用于访问 state bucket，实际部署区域由各环境 `terraform.tfvars` 的 `region` 决定）；
- 每个 workflow 使用 `concurrency` 保证同一环境同一操作不并发；Terraform 侧由 S3 原生锁（`use_lockfile`）兜底；
- 新增环境目录后无需改 workflow：`env` 为自由输入，执行前校验 `envs/<env>/Makefile` 存在（`make list` 可查看全部环境）。

## 现有 state 兼容说明（从单集群重构迁移）

- **根模块 moved 块**：`module.*` → `module.*["prod-cluster"]`，仅对 usa 的 `prod-cluster` 生效；使用 `envs/prod/usa/backend.hcl` + `envs/prod/usa/terraform.tfvars` 首次 `plan` 时 state 无损迁移；jp / dev 等新 state 中不存在旧地址，会自动忽略这些 moved 块；
- **模块内 moved 块**：节点组 / Launch Template 迁移到 `this["default"]`，Addon 保持原地址（仅对存在旧地址的 state 生效）；
- **遗留名称显式保留**：`envs/prod/usa/terraform.tfvars` 中的 `EKS-Master`、`ed-eks-worker`、`EKS-worker-nodes-profile`、`ed-eks-autoscaler-policy`、`Worker node security group`、`worker-node-launch-template`、`Worker-Node-Group` 用于避免资源替换，**不要删除**；jp 为新建集群，不能复用这些名称（IAM 是全局资源），全部使用按 `cluster_name` 派生的名称；
- **tags**：所有资源标签仍为 `Env` / `Type` / `Cluster` / `ManagedBy`（由各 module 显式拼接 + provider `default_tags` 补 `ManagedBy`）。首次 plan 预期仅有少量 tag 级 in-place 更新（安全组规则新增 `Name` tag、节点组 / Launch Template 的 `Name` tag 体现节点组 key），不应出现 `replace` / `destroy`；
- 首次迁移前请先 `terraform state pull > backup/terraform.tfstate.$(date +%s)` 备份，并仔细检查 `plan` 输出。

## 版本与语法兼容性

- **Terraform**：`required_version = ">= 1.11.0, < 2.0.0"`；`moved`、`nullable`、变量 `validation`、`optional()`、`templatefile`、`for_each` 等语法均为 Terraform 1.11+ 稳定特性；
- **AWS Provider 6.x**：布尔参数统一使用 `true` / `false`；`aws_eks_cluster`、`aws_eks_node_group`、`aws_eks_addon`、`aws_eks_addon_version`、`aws_launch_template` 等参数与 v6 文档一致；
- **Backend**：S3 原生 `use_lockfile = true`，bucket/key/region 通过环境级 `backend.hcl` 传入。

## 后续建议

- 收敛 `endpoint_public_access_cidrs` 或关闭公有 Endpoint（保留私有 Endpoint，配合专线 / 跳板访问），进一步降低控制平面暴露面；
- 单 NAT Gateway 为单点，生产高可用可改为每 AZ 一个 NAT Gateway + 各自私有路由表；
- 生产 RDS 实例按需启用 `multi_az`、`backup_retention_period`、`deletion_protection`，并提供 `kms_key_arn`；
- 提供 KMS Key 并设置 `kms_key_arn` 启用 Secrets envelope encryption；
- 生产环境将节点组 `instance_size` 提升至 `t3.medium` 及以上规格；
- 按需通过 `extra_addons` 启用 EBS CSI Driver 等托管 Addon；
- AWS Load Balancer Controller（LBC）已作为 k8s 应用 `aws-load-balancer-controller` 纳入（`prod-use1-cluster` 已启用并配好 IRSA），其它集群启用 Traefik / Teleport 的 NLB 前需先按 k8s/README.md 部署 LBC；
- `prod-use1-cluster` 已通过 `platform_irsa_roles` 配置 LBC 与 Teleport 的最小权限 IRSA Role（策略文件在 `envs/prod/use1/policies/`），并启用 teleport / cert-manager / external-dns（Cloudflare）/ letsencrypt-issuer（Cloudflare DNS-01）/ metrics-server / traefik。

## 调试工具

```bash
# 集群网络诊断（netshoot 临时 Pod，退出后自动删除）
./hack/run-nettools.sh
KUBE_CONTEXT=prod-cluster ./hack/run-nettools.sh
```
