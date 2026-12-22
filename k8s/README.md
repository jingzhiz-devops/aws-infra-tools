# k8s 多集群应用部署

按「**公共应用定义 + 集群级变量目录**」组织，多个 EKS 集群时，每个集群想装什么应用、用什么配置，全部通过 `CLUSTER` 变量对应到 `k8s/clusters/<cluster>/` 目录，无需改脚本。

## 目录结构

```text
k8s/
├── Makefile                          # 封装 list / render / apply / delete
├── k8s-apps.sh                       # 具体执行逻辑（Helm / Kustomize）
├── apps/                             # 应用公共定义（与集群无关）
│   ├── aws-load-balancer-controller/ # Helm：AWS Load Balancer Controller（3.8.0，kube-system）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── cert-manager/                 # Helm：证书管理（v1.19.3）
│   │   ├── app.env                   # Helm chart 元数据（仓库/版本/namespace）
│   │   └── values.yaml               # 公共 values 基线
│   ├── external-dns/                 # Helm：DNS 同步（1.20.0，基线 Route53；use1 覆盖为 Cloudflare）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── metrics-server/               # Helm：资源指标（3.13.0，kube-system）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── traefik/                      # Helm：Ingress 控制器（39.0.1，NLB 依赖 LBC）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── psmdb-operator/               # Helm：Percona MongoDB Operator（1.21.3，仅 Operator）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── teleport/                     # Helm：Teleport 集群（18.7.1，AWS 模式 DynamoDB+S3）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── bytebase/                     # Helm：Bytebase（chart 1.1.2 / app 3.17.0，外部 RDS PostgreSQL）
│   │   ├── app.env
│   │   └── values.yaml
│   ├── bytebase-ingress/             # Kustomize：Bytebase Ingress（Traefik + cert-manager + external-dns）
│   │   ├── kustomization.yaml
│   │   └── ingress.yaml
│   ├── ebs-gp3-storageclass/         # Kustomize：EBS gp3 默认 StorageClass（依赖 aws-ebs-csi-driver Addon）
│   │   ├── kustomization.yaml
│   │   └── storageclass.yaml
│   ├── letsencrypt-issuer/           # Kustomize：Let's Encrypt ClusterIssuer（HTTP-01，Traefik）
│   │   ├── kustomization.yaml
│   │   └── clusterissuer.yaml
│   └── sample-application/
│       ├── kustomization.yaml
│       └── manifest.yaml             # 示例应用（Deployment/Service/PDB）
└── clusters/                         # 目录名 = Terraform clusters 中的 cluster_name
    ├── prod-cluster/                 # 对应 envs/prod/usa（us-west-2）
    │   ├── cert-manager/values.yaml
    │   ├── external-dns/values.yaml
    │   ├── metrics-server/values.yaml
    │   ├── traefik/values.yaml       # 2 副本
    │   └── sample-application/kustomization.yaml
    ├── prod-jp-cluster/              # 对应 envs/prod/jp（ap-northeast-1）
    │   ├── cert-manager/values.yaml
    │   ├── metrics-server/values.yaml
    │   ├── traefik/values.yaml       # 2 副本
    │   └── sample-application/kustomization.yaml
    ├── prod-use1-cluster/            # 对应 envs/prod/use1（us-east-1，Cloudflare DNS + DNS-01）
    │   ├── aws-load-balancer-controller/values.yaml
    │   ├── cert-manager/values.yaml
    │   ├── ebs-gp3-storageclass/kustomization.yaml  # gp3 默认 StorageClass
    │   ├── external-dns/values.yaml  # Cloudflare provider（CF_API_TOKEN）
    │   ├── letsencrypt-issuer/kustomization.yaml  # Cloudflare DNS-01
    │   ├── metrics-server/values.yaml
    │   ├── teleport/values.yaml      # teleport.yaoyaoji.org
    │   ├── traefik/values.yaml       # 2 副本
    │   └── sample-application/kustomization.yaml
    └── dev-cluster/                  # 对应 envs/dev
        ├── cert-manager/values.yaml
        ├── metrics-server/values.yaml
        ├── traefik/values.yaml       # 1 副本
        └── sample-application/kustomization.yaml
```

## 核心约定（变量对应集群）

| 约定 | 含义 |
| --- | --- |
| `CLUSTER` 变量 | 对应 `k8s/clusters/<CLUSTER>/`，目录名使用 Terraform 中该集群的 `cluster_name` |
| `clusters/<cluster>/<app>/` 目录存在 | 表示「在该集群启用此应用」；不存在则不部署 |
| `clusters/<cluster>/<app>/values.yaml` | 该集群对 Helm 应用的覆盖变量（与 `apps/<app>/values.yaml` 合并，后者为公共基线） |
| `clusters/<cluster>/<app>/kustomization.yaml` | 该集群对 Kustomize 应用的 overlay（引用 `apps/<app>` 公共模板 + 集群 patch/labels） |
| `apps/<app>/app.env` | 存在则为 Helm 应用（定义 chart 仓库、版本、release、namespace） |
| `apps/<app>/kustomization.yaml` | 则为 Kustomize 应用（原生清单） |

当前应用矩阵（按集群启用）：

| 集群目录 | aws-load-balancer-controller | cert-manager | ebs-gp3-storageclass | external-dns | letsencrypt-issuer | metrics-server | teleport | traefik | sample-application |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `prod-cluster` | - | ✓（2 副本） | - | ✓（Route53，txtOwnerId=prod-cluster） | - | ✓ | - | ✓（2 副本） | ✓ |
| `prod-jp-cluster` | - | ✓（2 副本） | - | - | - | ✓ | - | ✓（2 副本） | ✓ |
| `prod-use1-cluster` | ✓（2 副本） | ✓（2 副本） | ✓（gp3 默认） | ✓（Cloudflare） | ✓（Cloudflare DNS-01） | ✓ | ✓（teleport.yaoyaoji.org） | ✓（2 副本） | ✓ |
| `dev-cluster` | - | ✓（1 副本） | - | - | - | ✓ | - | ✓（1 副本） | ✓ |

以下应用已提供公共定义与基线 values，但**默认不在任何集群启用**（按需在目标集群目录下创建启用目录与覆盖 values）：

| 应用 | 类型 | 说明 |
| --- | --- | --- |
| `aws-load-balancer-controller` | Helm | AWS Load Balancer Controller（生成 NLB；Traefik / Teleport 的 LoadBalancer 依赖，需平台 IRSA） |
| `psmdb-operator` | Helm | Percona Operator for MongoDB（仅 Operator，CR 创建数据库实例；tmk-infra 生产亦默认关闭） |
| `teleport` | Helm | Teleport 集群（AWS 模式：DynamoDB + S3 存储，需 IRSA + NLB/LBC） |
| `bytebase` | Helm | Bytebase 数据库变更管理平台（元数据用外部 RDS PostgreSQL，需先建立 `bytebase-pg-password` Secret） |
| `bytebase-ingress` | Kustomize | Bytebase 对外 Ingress（Traefik + cert-manager + external-dns） |
| `letsencrypt-issuer` | Kustomize | Let's Encrypt ClusterIssuer（公共基线为 HTTP-01；`prod-use1-cluster` overlay 改用 Cloudflare DNS-01） |

> chart 版本与基线 values 参考 tmk-infra `pkg/aws/platform/*`；external-dns 公共基线保持 AWS Route53 方案，`prod-use1-cluster` 因域名托管在 Cloudflare 覆盖为 Cloudflare provider。

## 用法

```bash
# 1) 先切换到目标集群的 kubeconfig（在各环境目录执行）
make -C envs/prod/usa kubeconfig
# 或：aws eks update-kubeconfig --name prod-cluster --region us-west-2

# 2) 查看集群与启用应用
make -C k8s list
make -C k8s list CLUSTER=prod-cluster

# 3) 渲染清单（不连接集群，便于先检查）
make -C k8s render CLUSTER=prod-cluster
make -C k8s render CLUSTER=prod-cluster APP=cert-manager

# 4) 部署（APP 为空 = 部署该集群启用的全部应用）
make -C k8s apply CLUSTER=prod-cluster
make -C k8s apply CLUSTER=prod-cluster APP=external-dns

# 5) 卸载某个应用（需输入 yes 确认）
make -C k8s delete CLUSTER=dev-cluster APP=cert-manager
```

在各环境目录里也可以直接用 make 封装（自动把该环境的 `CLUSTER_NAME` 作为 `CLUSTER` 传入）：

```bash
cd envs/prod/usa
make k8s-list
make k8s-render
make k8s-apply                      # 部署本集群启用的全部应用
make k8s-apply APP=cert-manager     # 只部署某个应用
```

> `apply` 需要本机 `kubectl` / `helm` 以及对应集群的 kubeconfig；Helm 应用渲染时会从 `app.env` 中的仓库拉取 chart（需要外网）。

## 平台组件说明

### ebs-gp3-storageclass（prod-use1-cluster 已启用）

集群默认 StorageClass（`gp3`，`provisioner: ebs.csi.aws.com`），为 PVC 提供动态 EBS 卷供给（StatefulSet / psmdb-operator 等依赖）。

1. 前置：Terraform 在 `clusters.<key>.extra_addons` 启用 EKS 托管 Addon `aws-ebs-csi-driver`（`envs/prod/use1/terraform.tfvars` 已开启）；EKS 模块会自动创建专用 IRSA Role（`<cluster_name>-ebs-csi-driver`）并绑定 `AmazonEBSCSIDriverPolicy`，无需在 `platform_irsa_roles` 中手工配置；
2. 部署：`make -C k8s apply CLUSTER=prod-use1-cluster APP=ebs-gp3-storageclass`（建议在任何需要 PVC 的应用之前执行）；Addon 未就绪时 PVC 会一直 `Pending`；
3. 参数：gp3 + ext4 + `encrypted: "true"` + 允许在线扩容 + `WaitForFirstConsumer`（EBS 卷是 AZ 级资源，延迟绑定到 Pod 调度所在 AZ）；`reclaimPolicy: Delete`，需保留数据的 PVC 请显式使用 `Retain` 或做好备份；
4. 默认类注解 `storageclass.kubernetes.io/is-default-class: "true"`：若集群中仍存在旧的默认 `gp2` StorageClass，请取消其默认标注，避免出现两个默认类。

### metrics-server（各默认集群启用）

采集节点/Pod 资源指标，供 `kubectl top` 与 HPA 使用；`args` 含 `--kubelet-insecure-tls`（EKS Kubelet 证书兼容），并启用 PDB。

### traefik（各默认集群启用）

- 作为默认 `IngressClass`（`isDefaultClass: true`），同时启用 `kubernetesIngress` 与 `kubernetesCRD`，写入 Ingress status 供 ExternalDNS 创建 DNS；
- 禁用 Dashboard，启用 Prometheus metrics；
- `service` 为 `LoadBalancer` 并带 `aws-load-balancer-scheme: internet-facing` 注解，**需要先安装 AWS Load Balancer Controller（LBC）**（tmk-infra 在 EKS Addon 部署 chart `aws-load-balancer-controller`，namespace `kube-system`）才能自动创建 NLB；若集群尚未安装 LBC，可先去掉 `apps/traefik/values.yaml` 中的 `aws-load-balancer-*` 注解（或等 LBC 就绪后再 apply Traefik）；
- 如需自定义带插件镜像与访问日志脱敏，参考 `apps/traefik/values.yaml` 末尾注释在集群 values 中覆盖（tmk-infra 的做法：`ghcr.io/timekettle/traefik-with-plugins`、`imagePullSecrets: github-registry`、access log JSON 脱敏 `Authorization`/`Cookie`）。

### aws-load-balancer-controller（prod-use1-cluster 已启用）

在集群内运行 AWS Load Balancer Controller（Helm chart 3.8.0，namespace `kube-system`），负责根据 Service / Ingress 注解创建 ALB / NLB；Traefik 与 Teleport 的 `LoadBalancer` Service 都依赖它。

1. 在 Terraform `platform_irsa_roles` 创建 IRSA Role 并内联 LBC 官方 IAM 策略（`envs/prod/use1/policies/aws-load-balancer-controller-iam-policy.json`；策略较长时用 `inline_policy_file` 引用仓库内 JSON 文件，避免 tfvars 堆砌大段 JSON）：

```hcl
platform_irsa_roles = {
  "aws-load-balancer-controller" = {
    cluster_key          = "prod-use1-cluster"
    namespace            = "kube-system"
    service_account_name = "aws-load-balancer-controller"
    inline_policy_file   = "envs/prod/use1/policies/aws-load-balancer-controller-iam-policy.json"
  }
}
```

2. 在 `k8s/clusters/<cluster>/aws-load-balancer-controller/values.yaml` 覆盖 `clusterName` / `region` / `vpcId` 与 `serviceAccount.annotations`（IRSA role-arn）；
3. `make -C k8s apply CLUSTER=<cluster> APP=aws-load-balancer-controller`（需在创建任何 `LoadBalancer` Service 之前就绪）。

### psmdb-operator（按需启用）

```bash
mkdir -p k8s/clusters/prod-cluster/psmdb-operator
cp k8s/apps/psmdb-operator/values.yaml k8s/clusters/prod-cluster/psmdb-operator/values.yaml
make -C k8s apply CLUSTER=prod-cluster APP=psmdb-operator
```

部署后在任意 namespace 创建 `PerconaServerMongoDB` CR 即可拉起 MongoDB 副本集（详见 Percona 官方文档）。

### Teleport（按需启用，依赖 LBC + cert-manager + external-dns）

1. 准备存储资源（可复用 `s3_buckets` 配置创建 `sessionRecordingBucket`；DynamoDB 表 `teleport-cluster-state` / `teleport-audit-events` 由 Teleport 启动时按策略自动创建）；
2. 在 Terraform 中通过 `platform_irsa_roles` 为 Teleport ServiceAccount 创建 IRSA Role（示例；策略较长时可像 `envs/prod/use1/policies/teleport-irsa.json` 一样外置为 JSON 文件并用 `inline_policy_file` 引用）：

```hcl
platform_irsa_roles = {
  "teleport" = {
    cluster_key          = "prod-cluster"
    namespace            = "teleport"
    service_account_name = "teleport"
    inline_policy_json = jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Sid    = "ClusterStateStorage"
          Effect = "Allow"
          Action = [
            "dynamodb:BatchWriteItem", "dynamodb:UpdateTimeToLive", "dynamodb:PutItem",
            "dynamodb:DeleteItem", "dynamodb:Scan", "dynamodb:Query", "dynamodb:DescribeStream",
            "dynamodb:UpdateItem", "dynamodb:DescribeTimeToLive", "dynamodb:CreateTable",
            "dynamodb:DescribeTable", "dynamodb:GetShardIterator", "dynamodb:GetItem",
            "dynamodb:ConditionCheckItem", "dynamodb:UpdateTable", "dynamodb:GetRecords",
            "dynamodb:UpdateContinuousBackups"
          ]
          Resource = [
            "arn:aws:dynamodb:*:*:table/teleport-cluster-state",
            "arn:aws:dynamodb:*:*:table/teleport-cluster-state/stream/*"
          ]
        },
        {
          Sid    = "ClusterEventsStorage"
          Effect = "Allow"
          Action = [
            "dynamodb:CreateTable", "dynamodb:BatchWriteItem", "dynamodb:UpdateTimeToLive",
            "dynamodb:PutItem", "dynamodb:DescribeTable", "dynamodb:DeleteItem",
            "dynamodb:GetItem", "dynamodb:Scan", "dynamodb:Query", "dynamodb:UpdateItem",
            "dynamodb:DescribeTimeToLive", "dynamodb:UpdateTable",
            "dynamodb:UpdateContinuousBackups"
          ]
          Resource = [
            "arn:aws:dynamodb:*:*:table/teleport-audit-events",
            "arn:aws:dynamodb:*:*:table/teleport-audit-events/index/*"
          ]
        },
        {
          Sid    = "BucketActions"
          Effect = "Allow"
          Action = [
            "s3:ListBucketVersions", "s3:ListBucketMultipartUploads", "s3:ListBucket",
            "s3:GetEncryptionConfiguration", "s3:GetBucketVersioning"
          ]
          Resource = "arn:aws:s3:::<session-recording-bucket>"
        },
        {
          Sid    = "ObjectActions"
          Effect = "Allow"
          Action = [
            "s3:GetObjectVersion", "s3:GetObjectRetention", "s3:GetObject",
            "s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion",
            "s3:ListMultipartUploadParts", "s3:AbortMultipartUpload"
          ]
          Resource = "arn:aws:s3:::<session-recording-bucket>/*"
        }
      ]
    })
  }
}
```

3. 在集群 values `k8s/clusters/<cluster>/teleport/values.yaml` 中补充运行时字段（注意：chart 18.x HA 模式会把 Auth / Proxy 拆成 `teleport-auth` 与 `teleport-proxy` 两个 Deployment，分别使用 ServiceAccount `teleport` / `teleport-proxy`；IRSA 注解需写在**顶层** `annotations.serviceAccount`，chart 18.7.1 不读取 `serviceAccount.annotations`）：

```yaml
clusterName: teleport.example.com

proxy:
  annotations:
    service:
      external-dns.alpha.kubernetes.io/hostname: teleport.example.com

annotations:
  serviceAccount:
    eks.amazonaws.com/role-arn: arn:aws:iam::<account-id>:role/<platform_irsa_roles 输出的 role_arn>

serviceAccount:
  create: true
  name: teleport

aws:
  region: us-west-2
  backendTable: teleport-cluster-state
  auditLogTable: teleport-audit-events
  sessionRecordingBucket: <session-recording-bucket>
```

4. 初始化第一个管理员：`kubectl -n teleport exec -it deploy/teleport-auth -- tctl users add admin --roles=editor,access --logins=<your-login>`（HA 模式 Auth 的 Deployment 名为 `teleport-auth`；或 `kubectl -n teleport port-forward svc/teleport 3080:443` 后在浏览器完成注册）。

5. 注册所在 EKS 集群（Kubernetes 访问）：
   - `teleport-cluster` chart 默认在 Auth Pod 内启用 `kubernetes_service`，自动注册其所在 EKS 集群（in-cluster ServiceAccount 连接 API Server，chart 创建的 `ClusterRole teleport` 已授予 impersonate 权限）；不设置 `kubeClusterName` 时资源名默认取 `clusterName`（`teleport.yaoyaoji.org`）。`prod-use1-cluster` 在集群 values 中设置 `kubeClusterName: prod-use1-cluster`，与 Terraform `cluster_name` 对齐；
   - 应用 Teleport 角色 `kube-admin`（`kubernetes_groups: system:masters`，对应 K8s 内置 `cluster-admin`）并赋给管理员用户：

```bash
kubectl -n teleport exec -i deploy/teleport-auth -- tctl create -f - < k8s/apps/teleport/roles.yaml
kubectl -n teleport exec deploy/teleport-auth -- tctl users update admin --set-roles=editor,access,kube-admin
```

   - 客户端访问：`tsh login --proxy=teleport.yaoyaoji.org:443 --auth=local --user=admin` → `tsh kube login prod-use1-cluster` → `kubectl get nodes`；
   - 其它 EKS 集群（非 Teleport 所在集群）需在各集群部署 `teleport-kube-agent` chart 接入。

> 注意：Teleport chart 会自动创建包含 `teleport.<domain>` 与通配符 `*.teleport.<domain>` 的 Certificate，HTTP-01 无法签发通配符证书——ClusterIssuer 需配置支持 DNS-01 的 solver（`prod-use1-cluster` 使用 Cloudflare DNS-01，见下节）。

### Cloudflare DNS（prod-use1-cluster 专用：external-dns + ClusterIssuer DNS-01）

`prod-use1-cluster`（`envs/prod/use1`，us-east-1，域名 `yaoyaoji.org` 托管在 Cloudflare）与其它集群的差异：

- `external-dns`：`k8s/clusters/prod-use1-cluster/external-dns/values.yaml` 覆盖 `provider.name: cloudflare`，通过环境变量 `CF_API_TOKEN` 读取 K8s Secret `cloudflare-api-token`（key `api-token`），不需要 Route53 IRSA；
- `letsencrypt-issuer`：`k8s/clusters/prod-use1-cluster/letsencrypt-issuer/kustomization.yaml` 将 ClusterIssuer `letsencrypt-prod` 的邮箱改为 `admin@yaoyaoji.org`，并把 solver 替换为 Cloudflare DNS-01（`apiTokenSecretRef` 指向 `cloudflare-api-token`），以签发 Teleport 的通配符证书。

前置：在 Cloudflare 创建具备 `yaoyaoji.org` 的 `Zone → DNS → Edit` 权限的 API Token，然后在两个 namespace 各建一个同名 Secret（cert-manager ClusterIssuer 的 `apiTokenSecretRef` 读取 cluster resource namespace，默认即 `cert-manager`）：

```bash
# external-dns 命名空间（Deployment 启动前建立；namespace 不存在时先创建）
kubectl create namespace external-dns --dry-run=client -o yaml | kubectl apply -f -
kubectl -n external-dns create secret generic cloudflare-api-token --from-literal=api-token=<CF_API_TOKEN>

# cert-manager 命名空间（cert-manager 应用已创建该 namespace；如未创建先 apply cert-manager）
kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
kubectl -n cert-manager create secret generic cloudflare-api-token --from-literal=api-token=<CF_API_TOKEN>
```

`prod-use1-cluster` 推荐部署顺序（前提：Terraform 已 apply 出集群、S3 桶与两个 platform IRSA Role，kubeconfig 已切换）：

```bash
make -C k8s apply CLUSTER=prod-use1-cluster APP=ebs-gp3-storageclass # 需先 terraform apply 开启 aws-ebs-csi-driver Addon
make -C k8s apply CLUSTER=prod-use1-cluster APP=aws-load-balancer-controller
make -C k8s apply CLUSTER=prod-use1-cluster APP=cert-manager      # 先部署后再建 cert-manager 命名空间的 Cloudflare Secret
make -C k8s apply CLUSTER=prod-use1-cluster APP=metrics-server
make -C k8s apply CLUSTER=prod-use1-cluster APP=external-dns      # 需先建 external-dns 命名空间的 Cloudflare Secret
make -C k8s apply CLUSTER=prod-use1-cluster APP=traefik
make -C k8s apply CLUSTER=prod-use1-cluster APP=letsencrypt-issuer
make -C k8s apply CLUSTER=prod-use1-cluster APP=teleport
```

### Bytebase（按需启用，依赖 Traefik + cert-manager + ClusterIssuer + external-dns）

1. 在 Terraform 中创建 Bytebase 元数据库 RDS PostgreSQL（`rds_instances`，`username = "bytebase"`、`db_name = "bytebase"`）；
2. 通过 `platform_irsa_roles` 创建 Bytebase 的 IRSA Role，内联策略仅允许读取该 RDS 主用户 Secret（示例）：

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
          Sid    = "GetSecretValue"
          Effect = "Allow"
          Action = [
            "secretsmanager:GetSecretValue",
            "secretsmanager:DescribeSecret"
          ]
          Resource = "<rds_instances 输出的 master_user_secret_arn>"
        }
      ]
    })
  }
}
```

3. 从 RDS 主用户 Secret 创建 K8s Secret（`k8s/README.md` 约定的 `bytebase-pg-password` / key `password`）：

```bash
# 示例：RDS 实例 key 为 pg-prod-usw2-bytebase
SECRET_ARN=$(terraform output -json rds_instances | jq -r '.["pg-prod-usw2-bytebase"].master_user_secret_arn')
PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" --query SecretString --output text | jq -r .password)
kubectl create namespace bytebase --dry-run=client -o yaml | kubectl apply -f -
kubectl -n bytebase create secret generic bytebase-pg-password --from-literal=password="$PASSWORD"
```

4. 在集群 values `k8s/clusters/<cluster>/bytebase/values.yaml` 中覆盖 `external-url`、`externalPg.pgHost/pgPort` 与 `serviceAccount.annotations`（替换公共基线中的 example 占位）；
5. 启用 `letsencrypt-issuer`、`bytebase`、`bytebase-ingress` 三个应用目录，并在各自 overlay（Kustomize）或 values（Helm）中替换域名与邮箱：

```yaml
# k8s/clusters/<cluster>/letsencrypt-issuer/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../../apps/letsencrypt-issuer
patches:
  - target:
      kind: ClusterIssuer
      name: letsencrypt-prod
    patch: |-
      - op: replace
        path: /spec/acme/email
        value: platform@your-domain.com
```

```yaml
# k8s/clusters/<cluster>/bytebase-ingress/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../../apps/bytebase-ingress
patches:
  - target:
      kind: Ingress
      name: bytebase-ingress
    patch: |-
      - op: replace
        path: /metadata/annotations/external-dns.alpha.kubernetes.io~1hostname
        value: bytebase.your-domain.com
      - op: replace
        path: /spec/rules/0/host
        value: bytebase.your-domain.com
      - op: replace
        path: /spec/tls/0/hosts/0
        value: bytebase.your-domain.com
```

6. `make -C k8s apply CLUSTER=<cluster> APP=letsencrypt-issuer`（先确保 cert-manager 已就绪）→ `APP=bytebase` → `APP=bytebase-ingress`。

## 扩展方式

**1）给某个集群新增一个应用**

- 若应用是 Helm chart：新建 `k8s/apps/<app>/app.env`（chart 仓库/名称/版本/release/namespace）和 `values.yaml`（公共 values）；
- 若应用是原生 manifests：新建 `k8s/apps/<app>/kustomization.yaml` + 清单文件；
- 在需要的集群下新建 `k8s/clusters/<cluster>/<app>/`：
  - Helm 应用放 `values.yaml`（集群覆盖）；
  - Kustomize 应用放 `kustomization.yaml`（引用 `../../../apps/<app>` 并叠加 patch/labels）。

**2）新增一个 EKS 集群**

- 在 `envs/.../terraform.tfvars` 增加集群并 apply 后，新建 `k8s/clusters/<cluster_name>/`，把需要启用的应用目录复制进去即可；
- 不需要的应用不建目录即可，互不影响。

**3）同一个应用在不同集群用不同配置**

- 公共默认值放在 `k8s/apps/<app>/values.yaml`，集群差异放在对应 `k8s/clusters/<cluster>/<app>/values.yaml`（Helm 后者覆盖前者）；
- Kustomize 应用则在各自集群 overlay 里加 patch / labels。

## 注意事项

- `ebs-gp3-storageclass` 依赖 Terraform 开启 `aws-ebs-csi-driver` Addon（EKS 模块自动创建并绑定 IRSA Role `<cluster_name>-ebs-csi-driver`），Addon 未就绪时 PVC 会一直 `Pending`；
- `aws-load-balancer-controller`、`cert-manager`、`external-dns`、`metrics-server`、`traefik`、`psmdb-operator`、`teleport`、`bytebase` 的 chart 版本在 `apps/*/app.env` 中固定，升级时改版本号后先 `make render` 检查再 `apply`；
- `external-dns` 访问 Route53 建议用 IRSA（在集群 values 中填写 `serviceAccount.annotations` 的 `eks.amazonaws.com/role-arn`），并把 `domainFilters` 里的 `example.com` 换成实际域名；`prod-use1-cluster` 使用 Cloudflare provider（`CF_API_TOKEN` 来自 K8s Secret），不走 AWS IRSA；
- Traefik / Teleport 的 NLB 注解依赖 AWS Load Balancer Controller（LBC，公共定义 `apps/aws-load-balancer-controller`，`prod-use1-cluster` 已启用）；`teleport` 与 `bytebase-ingress` 的证书依赖 cert-manager + `letsencrypt-issuer`（ClusterIssuer `letsencrypt-prod`）：公共基线 HTTP-01 校验走 Traefik，`prod-use1-cluster` 改用 Cloudflare DNS-01（Teleport 证书含通配符，HTTP-01 无法签发）；
- Teleport 的 IRSA 注解需写在顶层 `annotations.serviceAccount`（chart 18.x HA 模式拆分 Auth/Proxy，18.7.1 不读取 `serviceAccount.annotations`）；Bytebase 等其它 chart 按其 values 结构写在 `serviceAccount.annotations`；
- `platform_irsa_roles` 同时支持 `inline_policy_json` 与 `inline_policy_file`（引用仓库内 JSON 文件，如 `envs/prod/use1/policies/*.json`），tfvars 中二者只能选其一；
- `prod-use1-cluster` 的 `sample-application` 目录同样处于启用状态，如只需部署平台组件请按 `APP=` 逐个 apply（或先移除该目录）；
- 本目录只负责「装什么、装到哪、用什么参数」，不保存任何凭证（凭证来自本机 kubeconfig 与 AWS SSO，K8s Secret 按上文步骤单独创建）。
