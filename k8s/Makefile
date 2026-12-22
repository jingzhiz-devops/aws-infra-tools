SHELL := /bin/bash
K8S_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# 变量对应集群：CLUSTER 对应 k8s/clusters/<CLUSTER>（取 Terraform 中该集群的 cluster_name）
CLUSTER ?=
# 可选：只操作某个应用；为空表示该集群启用的全部应用
APP ?=

.DEFAULT_GOAL := help
.PHONY: help list render apply delete

help:
	@echo "K8s 多集群应用管理（k8s/clusters/<CLUSTER>/ 存放集群级变量/覆盖）"
	@echo ""
	@echo "  make list   [CLUSTER=<集群>]              列出集群，或某集群启用的应用"
	@echo "  make render CLUSTER=<集群> [APP=<应用>]   渲染清单（不连接集群，便于检查）"
	@echo "  make apply  CLUSTER=<集群> [APP=<应用>]   部署到指定集群（需先配置 kubeconfig）"
	@echo "  make delete CLUSTER=<集群> APP=<应用>     卸载指定应用（需输入 yes 确认）"
	@echo ""
	@echo "可用集群: $$(ls -1 $(K8S_DIR)/clusters | tr '\n' ' ')"
	@echo "也可在各环境目录执行 make k8s-list / k8s-render / k8s-apply（自动带入该环境的 CLUSTER_NAME）"

list:
	@bash $(K8S_DIR)/k8s-apps.sh list "$(CLUSTER)"

render:
	@bash $(K8S_DIR)/k8s-apps.sh render "$(CLUSTER)" "$(APP)"

apply:
	@bash $(K8S_DIR)/k8s-apps.sh apply "$(CLUSTER)" "$(APP)"

delete:
	@bash $(K8S_DIR)/k8s-apps.sh delete "$(CLUSTER)" "$(APP)"
