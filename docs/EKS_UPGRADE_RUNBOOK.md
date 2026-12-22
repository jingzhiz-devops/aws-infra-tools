# EKS 集群版本升级 Runbook

> 适用范围：本仓库所有环境（`envs/dev`、`envs/prod/jp`、`envs/prod/use1`），均使用 `clusters = { "<cluster_key>" = { ... } }` 结构。
> 本文以 **prod-use1-cluster（us-east-1）1.35 → 1.36** 的真实升级为蓝本；其他环境只需替换环境路径、集群 key、节点组 key 与版本号。

**核心原则**：**先控制平面 → 再核心 Addon → 最后数据平面（节点组）**，每一步单独 apply、单独验证，通过后才进入下一步；全程同一时间只允许一个 `terraform apply`。

---

## 0. 先回答三个问题

### 0.1 需要手动备份 etcd 吗？

**不需要，也无法手动备份。** EKS 控制平面（含 etcd）完全由 AWS 托管：多 AZ 副本、自动快照与故障恢复，用户无权限也不应触碰 etcd。升级前真正需要备份的是「回滚基线」——见 [1.4 备份与回滚基线](#14-备份与回滚基线必须)。

### 0.2 升级失败怎么办？

EKS 升级天然分层可恢复，见 [4. 回滚与失败恢复](#4-回滚与失败恢复)：

| 层 | 失败后能否回退 | 处理方式 |
| --- | --- | --- |
| 控制平面 | 基本不可逆（不支持原地降级） | 升级前做好 API 兼容检查；失败时查看 update 报错，修复后重试或按备份重建 |
| Addon | 可回退（旧版本需兼容新控制平面），否则 roll forward | 将 tfvars 版本改回升级前记录值，targeted apply |
| 节点组 | 可回退 | 固定旧 AMI（`ami_id`）重新 apply 滚动回旧节点；滚动本身幂等，修复原因后可重试 |
| 业务负载 | 可恢复 | `backup/resources*.yaml` 留档 / Velero 快照（含 PVC 数据） |

### 0.3 升级流程速览

1. 准备与检查（访问凭证、preflight、PDB、容量、废弃 API）
2. 备份回滚基线（state / tfvars / 旧 AMI / 旧 LT / 旧 Addon 版本 / 资源清单）
3. Stage 1：升级控制平面（`cluster_version`）
4. Stage 2：升级核心 Addon（vpc-cni / kube-proxy / coredns）
5. Stage 3：临时扩容 1 节点 → 放开 `node_ami_version` 触发节点组滚动
6. 验证（`postcheck.sh` + 节点 kubelet 版本 + `terraform plan` 无差异）
7. 收尾（缩容回日常规格、清理临时文件、保留备份）

---

## 1. 升级前准备事项与考虑因素

### 1.1 环境与访问凭证准备

```bash
cd /Users/sanpangdan/Documents/GitHub/aws-infra-tools

# 按环境定义变量（后续命令全部复用）
export AWS_PROFILE=aws-infra-tools
export AWS_REGION=us-east-1
export ENV_DIR=envs/prod/use1
export CLUSTER_KEY=prod-use1-cluster      # clusters 的 map key
export CLUSTER_NAME=prod-use1-cluster     # 集群名（本例与 key 相同）
export NG_KEY=default                     # 节点组 key
export NG_NAME=prod-use1-cluster-default  # 节点组名 = <cluster_name>-<ng_key>
export OLD_VER=1.35
export NEW_VER=1.36
```

**AWS 凭证（new AWS experience / `aws login` 会话）**：

```bash
# 1) 登录（会打开浏览器授权；必要时后台执行）
aws login --profile aws-infra-tools

# 2) Terraform 不识别 ~/.aws/config 里的 login_session，每次执行 terraform 前导出临时凭证
eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"
echo "$AWS_CREDENTIAL_EXPIRATION"   # 查看过期时间
```

注意：
- **导出的是静态临时凭证，Terraform 不会自动刷新**；`aws` CLI 进程本身走 profile 可以自动刷新（但一旦在同一个 shell 里 export 了 `AWS_ACCESS_KEY_ID` 等变量，CLI 也会用静态凭证直到过期——新的 Bash 窗口/进程不受影响）。
- 长耗时操作（节点组滚动通常 15–30 分钟）开始前，确认 `AWS_CREDENTIAL_EXPIRATION` 至少还有 45 分钟余量；不足则重新 `aws login` 后再 export。详见 [3.2](#32-aws-login-导出凭证中途过期state-保存失败--锁残留)。

**kubectl 访问（`endpoint_public_access = false` 的集群，如 use1）**：

```bash
# use1 集群关闭了公网 API Endpoint，本地 kubectl 必须走 Teleport
tsh login --proxy teleport.yaoyaoji.org --user admin   # 需在可交互终端输入密码
tsh status                                             # 确认 Kubernetes cluster 与有效期
kubectl get nodes
```

注意：
- `tsh login` 需要交互输入密码，无法在非交互环境自动完成；升级窗口前先确认 `tsh status` 覆盖整个窗口。
- 若 `tsh` 过期导致 kubectl 不可用，AWS 侧升级/查询不受影响，可先用 `aws eks describe-*` 验证，稍后补跑 kubectl 检查（见 [3.8](#38-tsh-过期kubectl-不可用)）。

**确认无并发变更**：

```bash
aws eks describe-cluster --name "$CLUSTER_NAME" --query 'cluster.{version:version,status:status}' --output table
aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NG_NAME" \
  --query 'nodegroup.{status:status,update:update,scalingConfig:scalingConfig}' --output json
```

集群/节点组应为 `ACTIVE` 且无进行中 update；确认没有其他人在跑 `terraform apply`。

### 1.2 版本与兼容性确认

**目标版本与 Addon 版本（必须用 API 查询，不要盲信文档/搜索结果）**：

```bash
# 目标集群版本可用性确认（Kubernetes 版本）
aws eks describe-cluster-versions --query 'clusterVersions[?clusterVersion==`'"$NEW_VER"'`]' --output table

# 目标版本对应的 Addon 可用版本列表
for addon in vpc-cni kube-proxy coredns; do
  echo "--- ${addon}"
  aws eks describe-addon-versions --kubernetes-version "$NEW_VER" --addon-name "$addon" \
    --query 'addons[].addonVersions[].addonVersion' --output text
done
```

- **实际兼容的最高版本可能低于文档/网页显示值**。真实案例：某文档写 1.36 的 kube-proxy 为 `v1.36.0-eksbuild.77`，但线上 API 返回 1.36 可用最高只有 `v1.36.0-eksbuild.75`。以 `describe-addon-versions` 为准。
- **最小变更原则**：已在现网运行且仍在目标版本兼容列表内的 Addon（如本次 vpc-cni `v1.23.2-eksbuild.12`、coredns `v1.14.7-eksbuild.35`）可以不升级，只升必须升的（kube-proxy）。
- **tfvars 中显式锁定版本**（`vpc_cni_version` / `kube_proxy_version` / `coredns_version`）有利于可重复性与回滚；留空则会自动解析最新兼容版本，可能带来连带升级。

**本次 1.35 → 1.36 版本矩阵（示例）**：

| 组件 | 升级前 | 升级后 | 说明 |
| --- | --- | --- | --- |
| EKS 控制平面 | 1.35 | `1.36` | `clusters["prod-use1-cluster"].cluster_version` |
| vpc-cni | `v1.23.2-eksbuild.12` | `v1.23.2-eksbuild.12` | 与 1.36 兼容，保持不变 |
| kube-proxy | `v1.35.3-eksbuild.69` | `v1.36.0-eksbuild.75` | 必须跟随控制平面大版本 |
| coredns | `v1.14.7-eksbuild.35` | `v1.14.7-eksbuild.35` | 与 1.36 兼容，保持不变 |

**版本偏差（skew）与兼容性考虑**：

- 控制平面先升级，节点 kubelet 允许滞后于控制平面若干 minor（按 AWS/Kubernetes 版本偏差策略），但应尽快完成节点滚动；
- kube-proxy 大版本需与控制平面匹配，控制平面升级后要尽快升 kube-proxy；
- kubectl 建议与集群版本 ±1 minor；
- **废弃 API 检查**：升级前用 `kubent` 或 `pluto detect-all-in-cluster` 扫描集群，清理目标版本已移除的 API（Ingress 类、CRD、PSP、v1beta1 等）；同时确认 ingress-controller / cert-manager / operator / admission webhook 等组件支持目标版本；
- 若集群部署过 Cluster Autoscaler，升级窗口内暂停缩容，避免临时扩容的富余容量被回收。

### 1.3 业务与集群健康前置条件（零中断保障）

控制平面升级由 AWS 滚动完成，不会重启 Worker；**真正会造成 Pod 中断的是 Addon 更新与节点组滚动（drain）**。升级前逐项确认：

**业务侧**：
- 在线业务 `replicas >= 2`，并用 `topologySpreadConstraints` / `podAntiAffinity` 跨节点、跨 AZ 打散；
- 配置 `readinessProbe` / `livenessProbe`；容器正确处理 `SIGTERM`，配合 `preStop` 延迟与 `terminationGracePeriodSeconds`，让摘流先于退出；
- 经 ALB/NLB 暴露的服务确认 target deregistration delay 与 `preStop` 配合；
- PDB 合理：既能保护副本（如 3 副本 `minAvailable: 2`），又不能把可驱逐数堵死。

**集群侧**：

```bash
AWS_PROFILE=aws-infra-tools AWS_REGION=us-east-1 CLUSTER_NAME=$CLUSTER_NAME ./scripts/preflight.sh "$NEW_VER"
```

重点人工确认（脚本只是辅助）：
1. 集群 `ACTIVE`，无进行中的 update；
2. 所有节点 `Ready`，无非 Running/Succeeded 的 Pod；
3. **PDB 检查（最容易踩坑）**：

   ```bash
   kubectl get pdb -A     # 重点看 ALLOWED DISRUPTIONS 列
   ```

   任何影响工作负载的 PDB 若 `ALLOWED DISRUPTIONS = 0`，drain 时就会卡死并最终导致节点组更新失败（`PodEvictionFailure`）。典型反例：**单副本组件 + PDB `minAvailable: 1`**（本次升级中 metrics-server 就是如此）。
   - 修复方式二选一：副本数扩到 ≥ 2（保留 `minAvailable: 1`）；或单副本组件改用 `maxUnavailable: 1` 而不是 `minAvailable: 1`。
   - 仓库已修复：`k8s/clusters/prod-use1-cluster/metrics-server/values.yaml` 增加 `replicaCount: 2`，与 PDB `minAvailable: 1` 配套。
   - 同时检查 `kubectl -n kube-system get deploy coredns`：需 ≥ 2 副本且全部 Ready（`OVERWRITE` 方式的 Addon 更新会滚动重启它）。
4. 容量评估：drain 出来的 Pod 必须能在剩余节点上调度。建议临时扩容 1 个节点（见 Stage 3）；同时确认实例类型受账号计划允许（new AWS experience FREE 计划仅允许 Free Tier 合格实例，如 `c7i-flex.large`，`t3.medium` 等方式会被拒绝）。

### 1.4 备份与回滚基线（必须）

```bash
BACKUP_DIR="backup/${CLUSTER_NAME}-upgrade-$(date +%Y%m%d)"
mkdir -p "$BACKUP_DIR"

# 确保已导出 AWS 凭证（CLI 能够读取 state bucket）
eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"

# 1) Terraform state 与当前 tfvars
terraform -chdir=. state pull > "${BACKUP_DIR}/terraform.tfstate"
cp "${ENV_DIR}/terraform.tfvars" "${BACKUP_DIR}/terraform.tfvars"

# 2) 升级前集群信息 / 旧 AMI / 旧 Launch Template / 旧 Addon 版本
aws eks describe-cluster --name "$CLUSTER_NAME" \
  --query 'cluster.{version:version,platformVersion:platformVersion,status:status}' \
  > "${BACKUP_DIR}/cluster.json"

aws ssm get-parameter \
  --name "/aws/service/eks/optimized-ami/${OLD_VER}/amazon-linux-2023/x86_64/standard/recommended/image_id" \
  --query Parameter.Value --output text | tee "${BACKUP_DIR}/old_ami_id.txt"

aws ec2 describe-launch-template-versions \
  --launch-template-name "${CLUSTER_NAME}-${NG_KEY}-lt" --versions '$Latest' \
  --query 'LaunchTemplateVersions[0].{VersionNumber:VersionNumber,ImageId:LaunchTemplateData.ImageId}' \
  > "${BACKUP_DIR}/old_launch_template.json"

for addon in vpc-cni kube-proxy coredns; do
  aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name "$addon" \
    --query 'addon.{addon:addonName,version:addonVersion,status:status}' --output text
done | tee "${BACKUP_DIR}/addons_before.txt"

# 3) 集群内资源清单与节点快照（若有 Velero，建议额外做含 PVC 数据的快照）
kubectl get all,cm,secret,pdb,ingress,sa -A -o yaml > "${BACKUP_DIR}/resources.yaml"
kubectl get nodes -o wide > "${BACKUP_DIR}/nodes.txt"
```

| 备份项 | 用途 |
| --- | --- |
| `terraform.tfstate` | 升级前 state 留底 |
| `terraform.tfvars` | 配置回滚对照 |
| `old_ami_id.txt` / `old_launch_template.json` | 节点组回滚到旧 AMI 的关键 |
| `addons_before.txt` | Addon 回退到旧版本的依据 |
| `resources.yaml` / `nodes.txt` | 应急重建参考 |

> `backup/` 目录已被 `.gitignore` 忽略；升级稳定后再清理。

### 1.5 Plan 审阅

```bash
eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"
terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars -out=${ENV_DIR}/tfplan
```

仔细确认：
- 控制平面版本、Addon 版本、Launch Template 镜像（AMI）变化、节点组滚动更新；
- 是否有意料之外的 `destroy` / `replace`（IAM detach、安全组变更等）；
- 也可用 Make 封装：`make -C envs/prod/use1 plan`（等价于 init + plan，计划写到 `envs/prod/use1/tfplan`），审阅后 `make -C envs/prod/use1 apply`。

**推荐分阶段**，避免控制平面 / Addon / 节点组在同一 apply 里一起动：
- 方法 A（推荐）：临时在 tfvars 中固定 `node_ami_version = "<OLD_VER>"`，先让控制平面与 Addon 升级时节点组"不动"；
- 方法 B：用 `-target` 分批 apply（见第 2 节各 Stage）。

两种方式都要保证每一步的 plan 只包含该阶段预期的变更。

### 1.6 变更窗口

- 避开业务发布、批处理高峰、大促等时段；
- 窗口内冻结业务侧对集群（尤其是 PDB、副本数、Webhook）的变更；
- 全程只允许一个 `terraform apply` 运行。

---

## 2. 升级流程

### 前置：修改 tfvars（阶段 1 / 2 三处 + 阶段 3 一处）

编辑 `${ENV_DIR}/terraform.tfvars`：

```hcl
clusters = {
  "prod-use1-cluster" = {
    cluster_version = "1.36"            # 1) 目标版本

    # 2) 锁定 Addon 版本（用 API 查询到的兼容版本）
    vpc_cni_version    = "v1.23.2-eksbuild.12"   # 保持
    kube_proxy_version = "v1.36.0-eksbuild.75"   # 必须升级
    coredns_version    = "v1.14.7-eksbuild.35"   # 保持

    # 3) 临时固定节点 AMI 版本，防止阶段 1/2 联动节点组滚动（阶段 3 再删除/更新）
    # node_ami_version = "1.35"

    node_groups = {
      "default" = {
        ...
        max_unavailable = 1
      }
    }
  }
}
```

> `modules/eks` 中 `node_ami_kubernetes_version = coalesce(var.node_ami_version, var.cluster_version)`：`node_ami_version` 显式赋值时节点 AMI 跟随它，为空时跟随 `cluster_version`。

### Stage 1：升级控制平面

```bash
eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"

# 只 apply 控制平面资源（此时 tfvars 已含新 cluster_version 与临时 node_ami_version）
terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars \
  -target='module.eks["prod-use1-cluster"].aws_eks_cluster.eks' \
  -out=${ENV_DIR}/tfplan-stage1
terraform -chdir=. apply -input=false ${ENV_DIR}/tfplan-stage1
```

监控与验证（通常 10–20 分钟）：

```bash
aws eks describe-update --name "$CLUSTER_NAME" --update-id <update-id> \
  --query 'update.{status:status,errors:errors}' --output json
aws eks wait cluster-active --name "$CLUSTER_NAME"
aws eks describe-cluster --name "$CLUSTER_NAME" --query 'cluster.{version:version,status:status}' --output table
```

确认 `status = ACTIVE`、`version = 1.36` 再进入下一步。若报 `ResourceInUseException`（已有更新进行中），等待后重试同一条命令即可。**不要使用 `force_update_version` 绕过就绪检查。**

### Stage 2：升级核心 Addon

```bash
terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars \
  -target='module.eks["prod-use1-cluster"].aws_eks_addon.this["vpc-cni"]' \
  -target='module.eks["prod-use1-cluster"].aws_eks_addon.this["kube-proxy"]' \
  -target='module.eks["prod-use1-cluster"].aws_eks_addon.this["coredns"]' \
  -out=${ENV_DIR}/tfplan-stage2
terraform -chdir=. apply -input=false ${ENV_DIR}/tfplan-stage2
```

验证：

```bash
aws eks list-addons --cluster-name "$CLUSTER_NAME" --query 'addons' --output text
for a in vpc-cni kube-proxy coredns; do
  aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name "$a" \
    --query 'addon.{addon:addonName,version:addonVersion,status:status}' --output table
done
```

说明：
- Addon 均为 `resolve_conflicts_on_create/update = "OVERWRITE"`；若集群里存在自管理 CoreDNS/CNI 配置，升级前建议 `kubectl -n kube-system get deploy coredns -o yaml` 留档；
- `vpc-cni` / `kube-proxy` 为 DaemonSet 滚动重启，已有 Pod 网络不中断；`coredns` 会滚动重启 Deployment，必须多副本；
- 确认三个 Addon 均为 `ACTIVE` 且版本符合预期。

### Stage 3：升级数据平面（节点组滚动）

#### 3.1 临时扩容 1 个节点（强烈建议）

通过修改 tfvars 的 `scalingConfig` 并 apply（Terraform 原生，只改 capacity，不触发 AMI 滚动）：

```hcl
node_groups = {
  "default" = {
    ...
    desired_size    = 4   # 日常 3 → 临时 4
    min_size        = 3   # 日常 1 → 临时 3（保证缩容期不会提前掉到 3 以下）
    max_size        = 7
    max_unavailable = 1
  }
}
```

```bash
terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars \
  -target='module.eks["prod-use1-cluster"].aws_eks_node_group.this["default"]' \
  -out=${ENV_DIR}/tfplan-scaleup
# 确认 plan 只有 scaling_config 变化（无 LT 版本变化、无 replace）
terraform -chdir=. apply -input=false ${ENV_DIR}/tfplan-scaleup
```

> 也可用 `aws eks update-nodegroup-config --scaling-config minSize=3,desiredSize=4,maxSize=7` 直接在 AWS 侧调整（一次性运维操作），但完成后必须把 tfvars 改回一致，避免 plan 漂移。

#### 3.2 开放新 AMI，触发滚动

在 tfvars 中删除临时固定的 `node_ami_version`（或改为 `"1.36"`），让节点 AMI 跟随 `cluster_version`：

```bash
terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars \
  -target='module.eks["prod-use1-cluster"].aws_eks_launch_template.this["default"]' \
  -target='module.eks["prod-use1-cluster"].aws_eks_node_group.this["default"]' \
  -out=${ENV_DIR}/tfplan-stage3
# 审阅：LT 新版本 AMI=1.36 对应 EKS 优化 AMI；node group 指向 LT 最新版本
terraform -chdir=. apply -input=false ${ENV_DIR}/tfplan-stage3
```

> 这一步耗时最长（每个节点 drain + 新节点拉起 + 等待 Ready，3 节点通常 15–30 分钟）。`max_unavailable = 1` 保证每次只替换 1 个节点，始终保留 2 个可用节点。**开始前再次确认 `AWS_CREDENTIAL_EXPIRATION` 余量足够**（或此时重新 export）。

#### 3.3 滚动期间监控（另开窗口）

```bash
kubectl get nodes -w
kubectl get pods -A --field-selector=status.phase=Pending
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl get pdb -A
aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NG_NAME" \
  --query 'nodegroup.{status:status,health:health,update:update,launchTemplate:launchTemplate,scalingConfig:scalingConfig}' --output table
```

说明：
- 托管节点组会自动分批 drain 旧节点、拉起新节点，无需手工删节点；
- 滚动期间节点数可能短暂多于 `desired`（先拉新再终止旧），旧的被替换节点会短暂显示 `NotReady,SchedulingDisabled`，其上的 DaemonSet Pod 短暂 Pending 属正常，等 update 完成即收敛；
- 若卡住或失败，先排查 PDB / 副本 / 探针 / 容量，不要用强制驱逐或手工删节点绕过（见第 3 节）。

### Stage 4：升级后验证

```bash
# 1) 官方验证脚本
AWS_PROFILE=aws-infra-tools AWS_REGION=us-east-1 CLUSTER_NAME=$CLUSTER_NAME \
  ./scripts/postcheck.sh "$NEW_VER"

# 2) 节点 kubelet 版本（应全部为 v1.36.x）
kubectl get nodes -o custom-columns='NAME:.metadata.name,KUBELET:.status.nodeInfo.kubeletVersion,READY:.status.conditions[-1].type'
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded

# 3) Terraform 状态一致性（期望 exit=0: No changes）
eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"
terraform -chdir=. plan -detailed-exitcode -var-file=${ENV_DIR}/terraform.tfvars -input=false; echo "exit=$?"
```

业务验证按需进行：访问入口/健康检查、`kubectl rollout status`、关键指标与日志。

### Stage 5：收尾

1. 把 tfvars 节点组规格改回日常值（例：`desired_size = 3`、`min_size = 1`），plan 确认只有 `scaling_config` 变化（无 LT / 无 replace），apply 缩容：

   ```hcl
   desired_size = 3
   min_size     = 1
   ```

   ```bash
   terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars -out=${ENV_DIR}/tfplan-scaledown
   terraform -chdir=. apply -input=false ${ENV_DIR}/tfplan-scaledown
   ```

   等待节点数收敛到 3、所有 Ready：

   ```bash
   kubectl get nodes
   ```

2. 再跑一次 `terraform plan -detailed-exitcode` 确认 exit=0；
3. 清理临时文件（临时 tfplan、登录日志等），**保留 `backup/` 目录**；
4. 记录本次变更：修改的文件、最终版本矩阵、异常与处理过程。

---

## 3. 常见踩坑与处置

### 3.1 单副本 + PDB `minAvailable: 1` → 节点组滚动 `PodEvictionFailure`

- **现象**：节点组 update 状态 `Failed`，errors 里 `PodEvictionFailure` / `Reached max retries while trying to evict pods`，resourceIds 指向某个旧节点。
- **定位**：

  ```bash
  kubectl get pdb -A                                  # ALLOWED DISRUPTIONS = 0 的即是阻塞者
  kubectl get pods -A -o wide --field-selector spec.nodeName=<旧节点>
  kubectl describe pdb -n <ns> <pdb-name>             # 看 selector 对应哪个 Deployment
  ```

  本次真实案例：`kube-system/metrics-server` 只有 1 副本但 PDB `minAvailable: 1` → `ALLOWED DISRUPTIONS = 0` → 被驱逐失败。
- **处置**：
  1. 解除阻塞：`kubectl -n kube-system scale deployment metrics-server --replicas=2`（或调整 PDB）；确认 `kubectl get pdb -A` 中 allowed disruptions ≥ 1；
  2. 重新 `terraform plan`（失败后节点组 spec 会回退到旧 LT 版本，但 LT 最新版本已是新 AMI，plan 应只剩 node group update）→ apply 重试。
- **预防**：preflight 必看 `kubectl get pdb -A`；单副本组件不要配 `minAvailable: 1` 的 PDB（改用 `maxUnavailable: 1` 或副本 ≥ 2）；仓库已将 `k8s/clusters/prod-use1-cluster/metrics-server/values.yaml` 改为 `replicaCount: 2` + PDB `minAvailable: 1`（helm values 同步，避免下次 helm upgrade 回退）。

### 3.2 `aws login` 导出凭证中途过期：state 保存失败 / 锁残留

- **现象**（长耗时 `terraform apply` 跑到一半时）：
  - `PutObject ... ExpiredTokenException`（Failed to save state / Failed to persist state to backend）
  - `DescribeUpdate ... 403 ExpiredTokenException`（waiting for EKS Node Group update 中断）
  - `Error releasing the state lock`
  - 本地生成 `errored.tfstate`
- **关键认知**：**AWS 侧的资源更新不受影响、仍在继续执行**；Terraform 只是无法轮询和写回 state。不要急着重跑 apply。
- **恢复步骤**：

  ```bash
  # 1) 用纯 profile 的 aws CLI（自动刷新凭证，勿带过期静态 env）查看 AWS 侧 update 真实状态
  aws eks describe-update --name "$CLUSTER_NAME" --nodegroup-name "$NG_NAME" --update-id <update-id> \
    --query 'update.{status:status,errors:errors}' --output json
  aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NG_NAME" \
    --query 'nodegroup.{status:status,launchTemplate:launchTemplate,scalingConfig:scalingConfig}' --output json

  # 2) 若 S3 上有残留锁，读出 lock ID
  aws s3 cp s3://<state-bucket>/<state-key>.tflock -    # JSON 里的 "ID" 字段

  # 3) 归档 errored.tfstate（不要手改 state 文件）
  mv envs/prod/use1/errored.tfstate "backup/${CLUSTER_NAME}-upgrade-<date>/errored.tfstate"

  # 4) 解锁（确认无其他 apply 在运行）
  eval "$(aws configure export-credentials --profile aws-infra-tools --format env)"
  terraform -chdir=. force-unlock -force <lock-id>

  # 5) 重新 plan：refresh 会把远端真实状态（已升到 v4 的 LT / 节点组）读回来对齐
  terraform -chdir=. plan -var-file=${ENV_DIR}/terraform.tfvars -out=${ENV_DIR}/tfplan-recover
  #    - 若 AWS 侧 update 已 Successful：plan 只会剩「缩容/收尾」等剩余差异 → apply 该 plan（同时把 state 持久化）
  #    - 若 AWS 侧 update 已 Failed：先按 3.1 等修复原因，再 apply 重试
  ```

- **预防**：
  - 每次长耗时 `terraform apply` 前重跑一次 `aws login --profile aws-infra-tools` 并重新 `export-credentials`，确认 `AWS_CREDENTIAL_EXPIRATION` 余量 ≥ 45 分钟；
  - 把升级拆成小步骤（控制平面 / Addon / 扩容 / 滚动 / 缩容 分开 apply），缩短单次耗时；
  - 一旦中断，**先查 AWS 侧状态再决定重试**，不要盲目重复 apply。

### 3.3 Addon 版本：文档/网上值与线上 API 不一致

- 真实案例：文档写 1.36 的 kube-proxy 为 `v1.36.0-eksbuild.77`，线上 `describe-addon-versions --kubernetes-version 1.36` 返回可用最高只有 `v1.36.0-eksbuild.75`。
- 处置：以 API 查询结果为最终依据；其余已在兼容列表中的 Addon 保持不动（最小变更）。

### 3.4 `endpoint_public_access = false` 与 Teleport

- use1 集群关闭公网 API Endpoint，本地 kubectl 依赖 Teleport（`tsh`）；`tsh login` 需要交互输入密码，非交互环境无法完成——需在用户本机终端执行后继续。
- `tsh` 过期时 kubectl 报 relogin；此时 AWS 侧与 Terraform 操作不受影响，可先用 `aws eks describe-*` 验证，恢复 tsh 后再补 kubectl 验证。升级窗口前确认 `tsh status` 有效期覆盖整个操作窗口。

### 3.5 临时扩容忘记回退 / tfvars 与云端漂移

- 升级完成后务必把 tfvars 的 `desired_size` / `min_size` 改回日常值并 apply；否则下次 plan 会出现意外缩容差异。
- 如果曾用 `aws eks update-nodegroup-config` 手工扩缩容，同步更新 tfvars 保持一致；最后以 `terraform plan -detailed-exitcode` 返回 0 为准。

### 3.6 滚动过程中节点数短暂多于 desired / 节点 `SchedulingDisabled`

- 托管节点组替换开始时可能先拉起替换节点，再 cordon/drain 旧节点，期间节点数短暂 N+1、旧节点显示 `Ready,SchedulingDisabled` 或 `NotReady,SchedulingDisabled`、其上的 DaemonSet Pod 短暂 Pending。
- 这是正常过渡：**不要手删节点、不要强制驱逐**。等 update 完成（`describe-update`），再用缩容收敛到 `desired`，最后确认无异常 Pod。

### 3.7 Terraform state lock 残留

- 进程被中断/崩溃后 S3 锁文件 `<state-key>.tflock` 可能残留，后续命令报 `Error acquiring the state lock`。
- 先确认没有其他 apply 进程，再 `terraform force-unlock -force <lock-id>`（lock ID 在报错信息或 S3 `.tflock` 文件的 `ID` 字段里）。不要手动删除 state 文件，恢复 state 需先停掉所有并发任务并核对云端实际资源。

### 3.8 `tsh` 过期、kubectl 不可用

- 用 AWS CLI 替代验证：`aws eks describe-cluster` / `describe-nodegroup` / `describe-update` / `list-addons` / `describe-addon` / `ec2 describe-instances`（按 `eks:nodegroup-name` 过滤实例看 AMI 与启动时间）。
- `tsh login` 恢复后再补跑 `scripts/postcheck.sh` 与 kubectl 检查。

### 3.9 其他易忽略点

- 控制平面升级后 `terraform output` 中的 `cluster_version` 只有 apply 写回 state 后才会更新；以 `aws eks describe-cluster` 为准。
- plan 文件是一次性快照：云端被手工修改或 state 刷新后，必须重新 plan，不要复用旧 plan 文件。
- new AWS experience FREE 计划有实例类型限制（`t3.medium` 等会被拒绝）与单区域限制；选扩容规格前确认账号计划允许的实例类型（如 `c7i-flex.large`）。
- `backup/` 里的旧 AMI ID、旧 Addon 版本记录请保留到升级稳定后再清理。

---

## 4. 回滚与失败恢复

### 4.1 控制平面

- EKS 控制平面不支持原地降级。升级后若业务因废弃 API / 组件不兼容异常，应优先升级/修复相关组件（Ingress、Operator、Webhook、CRD 等）；
- 极端情况：按升级前备份（`resources.yaml` / Velero）在旧版本集群重建并切换流量；如 AWS 当前版本提供官方回滚窗口等特性，以 AWS 官方文档为准。

### 4.2 Addon 回滚

- 把 tfvars 中对应 `*_version` 改回 `backup/.../addons_before.txt` 记录的旧版本（先用 `describe-addon-versions --kubernetes-version <当前版本> --addon-name <name>` 确认旧版本仍兼容当前控制平面），再 targeted apply：

  ```bash
  terraform -chdir=. apply -var-file=${ENV_DIR}/terraform.tfvars \
    -target='module.eks["prod-use1-cluster"].aws_eks_addon.this["coredns"]'
  ```

- 若旧版本不兼容新控制平面，则只能升级到新版本最近兼容版（roll forward）。

### 4.3 节点组回滚

- 若新节点异常（NotReady、Pod 无法调度、启动脚本/AMI 故障），在 tfvars 的节点组下固定 `ami_id = "<backup/old_ami_id.txt 中的旧 AMI>"`，重新 plan + apply：Terraform 会用旧 AMI 生成新的 Launch Template 版本并再次滚动替换；
- 注意控制平面已升到新版本，旧 AMI kubelet 必须处于版本偏差允许范围内；稳定前保持 `ami_id` 固定，避免下次 apply 又解析回新 AMI；
- 手工排障顺序（仅在异常排查时使用，正常托管节点组会自动完成）：

  ```bash
  kubectl cordon <old-node-name>
  kubectl drain <old-node-name> --ignore-daemonsets --delete-emptydir-data
  kubectl delete node <old-node-name>
  ```

### 4.4 Apply 中断通用原则

- 修复报错原因后重新 `terraform plan` 确认剩余差异，再 `terraform apply` 续跑；不要手工删除云端资源制造 state 漂移；
- 回滚/恢复完成后跑 `scripts/postcheck.sh "$NEW_VER"`、业务健康检查，并确认 `terraform plan -detailed-exitcode` 返回 0。

---

## 5. 检查清单（可打印勾选）

### 升级前

- [ ] `aws login` 完成，Terraform 导出凭证 `AWS_CREDENTIAL_EXPIRATION` 余量 ≥ 45 分钟
- [ ] `tsh status` 有效（或确认其它 kubectl 访问方式）
- [ ] 集群与节点组 `ACTIVE`，无进行中 update；无并发 apply
- [ ] `preflight.sh <NEW_VER>` 通过：节点全 Ready、无异常 Pod
- [ ] `kubectl get pdb -A`：受影响 PDB 的 `ALLOWED DISRUPTIONS >= 1`（重点检查单副本 + `minAvailable: 1` 的组件）
- [ ] `coredns` ≥ 2 副本且 Ready
- [ ] `kubent` / `pluto` 无目标版本移除 API 残留；关键组件兼容目标版本
- [ ] `describe-addon-versions` 查到目标版本 Addon 实际可用版本并写入 tfvars
- [ ] 已完成备份：state / tfvars / 旧 AMI / 旧 LT / 旧 Addon 版本 / 资源清单
- [ ] 分阶段 plan 已审阅，无意外 destroy/replace
- [ ] 窗口内业务冻结、Cluster Autoscaler 已暂停缩容（如启用）

### 升级后

- [ ] 控制平面 `ACTIVE` 且版本 = `NEW_VER`
- [ ] 3 个 Addon `ACTIVE`，版本符合预期
- [ ] 所有节点 `Ready`，kubelet 版本 `v<NEW_VER>.x`
- [ ] `postcheck.sh <NEW_VER>` 全绿：无非 Running Pod
- [ ] 节点组已缩回日常规格（`desired_size` / `min_size`）
- [ ] `terraform plan -detailed-exitcode` 返回 0（No changes）
- [ ] 临时文件已清理，`backup/` 保留
- [ ] 业务验证通过（入口健康、指标、日志）

---

## 附录：关键文件与命令速查

| 项目 | 位置 / 命令 |
| --- | --- |
| 环境配置 | `envs/prod/use1/terraform.tfvars`、`envs/prod/use1/Makefile`、`mk/env.mk` |
| EKS 模块 | `modules/eks/main.tf`（`node_ami_version` 语义、LT `update_default_version=true`、Addon `OVERWRITE`） |
| 升级前检查 | `CLUSTER_NAME=<name> AWS_REGION=<region> ./scripts/preflight.sh <NEW_VER>` |
| 升级后检查 | `CLUSTER_NAME=<name> AWS_REGION=<region> ./scripts/postcheck.sh <NEW_VER>` |
| Make 封装 | `make -C envs/prod/use1 help`（init / plan / apply / preflight / postcheck / k8s-apply 等） |
| 强制解锁 | `terraform force-unlock -force <lock-id>`（先确认无并发 apply） |
| 查询 update | `aws eks describe-update --name <cluster> --nodegroup-name <ng> --update-id <id>` |
| 查询节点组 | `aws eks describe-nodegroup --cluster-name <cluster> --nodegroup-name <ng>` |
