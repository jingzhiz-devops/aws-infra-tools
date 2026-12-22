#!/usr/bin/env bash
# 按集群/应用维度渲染与部署 Kubernetes 资源
# 约定：
#   apps/<app>/app.env             -> Helm 应用（chart 元数据 + 公共 values.yaml）
#   apps/<app>/kustomization.yaml  -> Kustomize 应用（公共模板）
#   clusters/<cluster>/<app>/      -> 目录存在即表示该集群启用此应用，内容为该集群的覆盖变量
# 用法: k8s-apps.sh <list|render|apply|delete> [CLUSTER] [APP]
set -euo pipefail

K8S_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS_DIR="$K8S_DIR/apps"
CLUSTERS_DIR="$K8S_DIR/clusters"

die() { echo "ERROR: $*" >&2; exit 1; }

list_clusters() {
  find "$CLUSTERS_DIR" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort
}

require_cluster() {
  local cluster="$1"
  if [ -z "$cluster" ]; then
    die "请指定 CLUSTER=<集群名>（可用: $(list_clusters | tr '\n' ' ')）"
  fi
  if [ ! -d "$CLUSTERS_DIR/$cluster" ]; then
    die "未知集群 '$cluster'（可用: $(list_clusters | tr '\n' ' ')）"
  fi
}

# 判断应用类型：helm 或 kustomize
app_type() {
  local app="$1"
  if [ -f "$APPS_DIR/$app/app.env" ]; then
    echo "helm"
  elif [ -f "$APPS_DIR/$app/kustomization.yaml" ]; then
    echo "kustomize"
  else
    die "应用 '$app' 在 apps/ 下缺少 app.env 或 kustomization.yaml"
  fi
}

# 列出某集群启用的应用（clusters/<cluster>/<app> 目录存在且 apps/<app> 存在）
cluster_apps() {
  local cluster="$1" dir path name
  dir="$CLUSTERS_DIR/$cluster"
  for path in "$dir"/*/; do
    [ -d "$path" ] || continue
    name="$(basename "$path")"
    if [ -d "$APPS_DIR/$name" ]; then
      echo "$name"
    fi
  done | sort
}

# 解析本次要操作的应用列表：APP 为空表示该集群启用的全部应用
target_apps() {
  local cluster="$1" app_filter="$2" apps
  apps="$(cluster_apps "$cluster")"
  if [ -n "$app_filter" ]; then
    if ! printf '%s\n' "$apps" | grep -qx "$app_filter"; then
      die "集群 '$cluster' 未启用应用 '$app_filter'（已启用: $(printf '%s' "$apps" | tr '\n' ' ')）"
    fi
    echo "$app_filter"
  else
    if [ -z "$apps" ]; then
      die "集群 '$cluster' 没有启用任何应用"
    fi
    echo "$apps"
  fi
}

load_helm_meta() {
  # shellcheck disable=SC1090
  source "$APPS_DIR/$1/app.env"
  : "${HELM_REPO_URL:?app.env 缺少 HELM_REPO_URL}"
  : "${HELM_CHART_NAME:?app.env 缺少 HELM_CHART_NAME}"
  : "${HELM_CHART_VERSION:?app.env 缺少 HELM_CHART_VERSION}"
  : "${HELM_RELEASE_NAME:?app.env 缺少 HELM_RELEASE_NAME}"
  : "${HELM_NAMESPACE:?app.env 缺少 HELM_NAMESPACE}"
}

helm_values_args() {
  local cluster="$1" app="$2"
  HELM_VALUES_ARGS=(-f "$APPS_DIR/$app/values.yaml")
  if [ -f "$CLUSTERS_DIR/$cluster/$app/values.yaml" ]; then
    HELM_VALUES_ARGS+=(-f "$CLUSTERS_DIR/$cluster/$app/values.yaml")
  fi
}

render_one() {
  local cluster="$1" app="$2" type overlay
  type="$(app_type "$app")"
  overlay="$CLUSTERS_DIR/$cluster/$app"
  case "$type" in
    helm)
      load_helm_meta "$app"
      helm_values_args "$cluster" "$app"
      helm template "$HELM_RELEASE_NAME" "$HELM_CHART_NAME" \
        --repo "$HELM_REPO_URL" \
        --version "$HELM_CHART_VERSION" \
        --namespace "$HELM_NAMESPACE" \
        "${HELM_VALUES_ARGS[@]}"
      ;;
    kustomize)
      kubectl kustomize "$overlay"
      ;;
  esac
}

apply_one() {
  local cluster="$1" app="$2" type overlay
  type="$(app_type "$app")"
  overlay="$CLUSTERS_DIR/$cluster/$app"
  case "$type" in
    helm)
      load_helm_meta "$app"
      helm_values_args "$cluster" "$app"
      echo "==> helm upgrade --install $HELM_RELEASE_NAME ($app) -> 集群 $cluster"
      helm upgrade --install "$HELM_RELEASE_NAME" "$HELM_CHART_NAME" \
        --repo "$HELM_REPO_URL" \
        --version "$HELM_CHART_VERSION" \
        --namespace "$HELM_NAMESPACE" \
        --create-namespace \
        "${HELM_VALUES_ARGS[@]}"
      ;;
    kustomize)
      echo "==> kubectl apply -k $overlay"
      kubectl apply -k "$overlay"
      ;;
  esac
}

delete_one() {
  local cluster="$1" app="$2" type overlay
  type="$(app_type "$app")"
  overlay="$CLUSTERS_DIR/$cluster/$app"
  case "$type" in
    helm)
      load_helm_meta "$app"
      echo "==> helm uninstall $HELM_RELEASE_NAME --namespace $HELM_NAMESPACE"
      helm uninstall "$HELM_RELEASE_NAME" --namespace "$HELM_NAMESPACE"
      ;;
    kustomize)
      echo "==> kubectl delete -k $overlay --ignore-not-found"
      kubectl delete -k "$overlay" --ignore-not-found
      ;;
  esac
}

cmd="${1:-help}"
cluster="${2:-}"
app_filter="${3:-}"

case "$cmd" in
  list)
    if [ -z "$cluster" ]; then
      echo "可用集群（目录名 = Terraform clusters 中的 cluster_name）:"
      list_clusters | sed 's/^/  /'
    else
      require_cluster "$cluster"
      echo "集群 $cluster 启用的应用:"
      cluster_apps "$cluster" | sed 's/^/  /'
    fi
    ;;
  render|apply)
    require_cluster "$cluster"
    while IFS= read -r app; do
      [ -n "$app" ] || continue
      if [ "$cmd" = "render" ]; then
        echo "# --- cluster=$cluster app=$app ---"
        render_one "$cluster" "$app"
      else
        apply_one "$cluster" "$app"
      fi
    done < <(target_apps "$cluster" "$app_filter")
    ;;
  delete)
    require_cluster "$cluster"
    if [ -z "$app_filter" ]; then
      die "delete 必须指定 APP=<应用名>（每次只卸载一个应用）"
    fi
    app_ok="$(target_apps "$cluster" "$app_filter")"
    read -r -p "确认从集群 $cluster 卸载应用 $app_ok ? 输入 yes 确认: " confirm
    if [ "$confirm" != "yes" ]; then
      echo "已取消"
      exit 1
    fi
    delete_one "$cluster" "$app_ok"
    ;;
  *)
    echo "用法: k8s-apps.sh <list|render|apply|delete> [CLUSTER] [APP]" >&2
    exit 1
    ;;
esac
