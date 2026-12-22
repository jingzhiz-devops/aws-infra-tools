#!/usr/bin/env bash
# EKS 升级前只读检查脚本（不会修改集群或 AWS 资源）
# 用法：
#   ./scripts/preflight.sh [目标 Kubernetes 版本，例如 1.35]
#   CLUSTER_NAME=prod-cluster ./scripts/preflight.sh 1.35

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-prod-cluster}"
TARGET_VERSION="${1:-}"

for cmd in aws kubectl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: 未找到命令: $cmd" >&2
    exit 1
  fi
done

echo "==> 1. 检查 AWS 身份"
aws sts get-caller-identity --output table

echo
echo "==> 2. 查看 EKS 集群信息: ${CLUSTER_NAME}"
aws eks describe-cluster \
  --name "$CLUSTER_NAME" \
  --query 'cluster.{name:name,version:version,status:status,platformVersion:platformVersion,endpoint:endpoint,logTypes:logging.clusterLogging[?enabled==`true`].types[]}' \
  --output table

echo
echo "==> 3. 检查是否有进行中的集群更新"
IN_PROGRESS=$(aws eks list-updates --name "$CLUSTER_NAME" \
  --query 'updateIds[?status==`InProgress`].id' --output text || true)
if [[ -n "${IN_PROGRESS//[[:space:]]/}" && "${IN_PROGRESS}" != "None" ]]; then
  echo "WARNING: 存在进行中的更新，请等待完成后再升级: ${IN_PROGRESS}"
else
  echo "OK: 无进行中的更新"
fi

echo
echo "==> 4. 当前 Addon 版本与状态"
ADDONS=$(aws eks list-addons --cluster-name "$CLUSTER_NAME" --query 'addons' --output text)
for addon in $ADDONS; do
  aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name "$addon" \
    --query 'addon.{addon:addonName,version:addonVersion,status:status}' --output table
done

echo
echo "==> 5. 节点状态"
kubectl get nodes -o wide

echo
echo "==> 6. 非 Ready 节点（如有需先处理）"
kubectl get nodes --no-headers 2>/dev/null | awk '$2 != "Ready" { print }' || true

echo
echo "==> 7. 非 Running/Succeeded 的 Pod"
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded || true

echo
echo "==> 8. PodDisruptionBudget（确认 drain 时不会阻塞）"
kubectl get pdb -A || true

echo
echo "==> 9. 核心系统组件"
kubectl -n kube-system get deployment coredns || true
kubectl -n kube-system get daemonset kube-proxy aws-node || true

echo
echo "==> 10. 已废弃 API 检查（建议安装 kubent 或 pluto 后执行）"
echo "   kubent"
echo "   pluto detect-all-in-cluster"

if [[ -n "$TARGET_VERSION" ]]; then
  echo
  echo "==> 11. 目标版本 ${TARGET_VERSION} 的可用 Addon 版本"
  for addon in vpc-cni kube-proxy coredns; do
    echo "--- ${addon}"
    aws eks describe-addon-versions \
      --kubernetes-version "$TARGET_VERSION" \
      --addon-name "$addon" \
      --query 'addons[].addonVersions[].addonVersion' \
      --output text || true
  done
fi

echo
echo "升级前检查完成。请结合 docs/EKS_UPGRADE_RUNBOOK.md 与 terraform plan 结果确认后再执行变更。"
