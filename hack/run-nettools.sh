#!/usr/bin/env bash
# 在目标集群启动临时网络诊断 Pod（netshoot），退出后自动删除
# 用法：
#   ./hack/run-nettools.sh                                   # 使用当前 kubeconfig 上下文
#   KUBE_CONTEXT=prod-cluster ./hack/run-nettools.sh         # 指定 kubeconfig context
#   kubectl config get-contexts                              # 查看可用 context
set -euo pipefail

if ! command -v kubectl >/dev/null 2>&1; then
  echo "ERROR: 未找到命令: kubectl" >&2
  exit 1
fi

ARGS=(run nettools --image=nicolaka/netshoot:latest --rm -it --restart=Never)
if [ -n "${KUBE_CONTEXT:-}" ]; then
  ARGS+=(--context "$KUBE_CONTEXT")
fi

kubectl "${ARGS[@]}" -- bash
