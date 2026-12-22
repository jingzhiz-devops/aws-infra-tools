#!/usr/bin/env bash
# EKS 升级后只读验证脚本
# 用法：
#   ./scripts/postcheck.sh [期望的 Kubernetes 版本，例如 1.35]
#   CLUSTER_NAME=prod-cluster ./scripts/postcheck.sh 1.35

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-prod-cluster}"
EXPECTED_VERSION="${1:-}"
FAILED=0

for cmd in aws kubectl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: 未找到命令: $cmd" >&2
    exit 1
  fi
done

echo "==> 1. 控制平面版本与状态"
ACTUAL_VERSION=$(aws eks describe-cluster --name "$CLUSTER_NAME" --query 'cluster.version' --output text)
STATUS=$(aws eks describe-cluster --name "$CLUSTER_NAME" --query 'cluster.status' --output text)
echo "cluster=${CLUSTER_NAME} status=${STATUS} version=${ACTUAL_VERSION}"
if [[ "$STATUS" != "ACTIVE" ]]; then
  echo "ERROR: 集群状态不是 ACTIVE: ${STATUS}"
  FAILED=1
fi
if [[ -n "$EXPECTED_VERSION" && "$ACTUAL_VERSION" != "$EXPECTED_VERSION" ]]; then
  echo "ERROR: 控制平面版本为 ${ACTUAL_VERSION}，期望 ${EXPECTED_VERSION}"
  FAILED=1
fi

echo
echo "==> 2. 节点状态与 kubelet 版本"
kubectl get nodes -o wide
NODE_VERSIONS=$(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}')
echo "$NODE_VERSIONS"
while IFS=$'\t' read -r node version; do
  [[ -z "$node" ]] && continue
  if [[ -n "$EXPECTED_VERSION" && "$version" != v${EXPECTED_VERSION}* ]]; then
    echo "WARNING: 节点 ${node} kubelet 版本为 ${version}，期望 v${EXPECTED_VERSION}*（节点滚动更新可能仍在进行）"
  fi
done <<< "$NODE_VERSIONS"

echo
echo "==> 3. 非 Ready 节点"
NOT_READY=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 != "Ready" { print }' || true)
if [[ -n "$NOT_READY" ]]; then
  echo "ERROR: 存在非 Ready 节点:"
  echo "$NOT_READY"
  FAILED=1
else
  echo "OK: 所有节点 Ready"
fi

echo
echo "==> 4. Addon 状态"
ADDONS=$(aws eks list-addons --cluster-name "$CLUSTER_NAME" --query 'addons' --output text)
for addon in $ADDONS; do
  aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name "$addon" \
    --query 'addon.{addon:addonName,version:addonVersion,status:status}' --output table
  ADDON_STATUS=$(aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name "$addon" --query 'addon.status' --output text)
  if [[ "$ADDON_STATUS" != "ACTIVE" ]]; then
    echo "ERROR: Addon ${addon} 状态为 ${ADDON_STATUS}"
    FAILED=1
  fi
done

echo
echo "==> 5. 非 Running/Succeeded 的 Pod"
BAD_PODS=$(kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded --no-headers 2>/dev/null || true)
if [[ -n "$BAD_PODS" ]]; then
  echo "$BAD_PODS"
else
  echo "OK: 所有 Pod 运行正常"
fi

echo
echo "==> 6. 核心系统组件"
kubectl -n kube-system get deployment coredns || true
kubectl -n kube-system get daemonset kube-proxy aws-node || true

exit "$FAILED"
