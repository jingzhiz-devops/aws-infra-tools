# 通用 Make 封装（由各环境 Makefile include）
# 约定：各环境 Makefile 需先定义 ENV_DIR / ROOT_DIR / CLUSTER_NAME / REGION / K8S_VERSION

SHELL := /bin/bash

# 自动推导环境相对路径（如 envs/prod/usa）及根 Makefile 的 ENV 参数（如 prod/usa）
ENV_REL      := $(patsubst $(ROOT_DIR)/%,%,$(patsubst %/,%,$(ENV_DIR)))
ENV_ARG      := $(patsubst envs/%,%,$(ENV_REL))
VAR_FILE     := $(ENV_REL)/terraform.tfvars
BACKEND_FILE := $(ENV_REL)/backend.hcl
PLAN_FILE    := $(ENV_REL)/tfplan
TF           := terraform -chdir=$(ROOT_DIR)

# 可选参数：
#   AWS_PROFILE=xxx        指定 AWS CLI profile（通常在各环境 Makefile 中默认）
#   KUBECTL_PROFILE=xxx    make kubeconfig 使用的 AWS CLI profile（优先于 AWS_PROFILE）
#   EKS_ADMIN_ROLE_ARN=xxx make kubeconfig 时传入 --role-arn（集群管理 IAM Role，需配合 EKS Access Entry）
#   SSO_LOGIN=1            make login 时先执行 aws sso login
#   APP=xxx                k8s-apply / k8s-render 时只操作指定应用（空 = 本集群全部应用）
#   FORCE=1                make destroy 跳过交互确认（仅供 CI 使用，已在 workflow 侧做二次确认）
AWS_PROFILE        ?=
KUBECTL_PROFILE    ?=
EKS_ADMIN_ROLE_ARN ?=
SSO_LOGIN          ?= 0
APP                ?=
FORCE              ?= 0
KUBECTL_AWS_PROFILE := $(if $(KUBECTL_PROFILE),$(KUBECTL_PROFILE),$(AWS_PROFILE))

.DEFAULT_GOAL := help
.PHONY: help login kubeconfig init fmt fmt-check validate plan apply output preflight postcheck k8s-list k8s-render k8s-apply destroy

help:
	@echo "环境: $(ENV_REL) | 集群: $(CLUSTER_NAME) | 区域: $(REGION) | K8s: $(K8S_VERSION)"
	@echo ""
	@echo "用法（在当前环境目录执行，或在仓库根目录 make -C $(ENV_REL) <target> / make <target> ENV=$(ENV_ARG)）："
	@echo "  make login        检查 AWS 身份（SSO：make login SSO_LOGIN=1 AWS_PROFILE=xxx）"
	@echo "  make kubeconfig   更新 kubectl kubeconfig（aws eks update-kubeconfig，可带 EKS_ADMIN_ROLE_ARN）"
	@echo "  make init         terraform init -reconfigure（按本环境 backend.hcl 初始化/切换 state）"
	@echo "  make fmt          terraform fmt -recursive"
	@echo "  make fmt-check    terraform fmt -check -recursive"
	@echo "  make validate     terraform validate（会先执行 init）"
	@echo "  make plan         init + plan，计划文件写入 $(PLAN_FILE)"
	@echo "  make apply        应用 $(PLAN_FILE)（需先 make plan）"
	@echo "  make output       查看 terraform output"
	@echo "  make preflight    运行升级前检查 scripts/preflight.sh $(K8S_VERSION)"
	@echo "  make postcheck    运行升级后检查 scripts/postcheck.sh $(K8S_VERSION)"
	@echo "  make k8s-list     查看集群 $(CLUSTER_NAME) 在 k8s/clusters/ 下启用的应用"
	@echo "  make k8s-render [APP=xxx]  渲染本集群 k8s 应用清单（不连集群）"
	@echo "  make k8s-apply [APP=xxx]   部署本集群 k8s 应用（需先 make kubeconfig）"
	@echo "  make destroy      销毁本环境资源（需输入环境名确认，慎用；CI 用 FORCE=1）"

login:
	@if [ "$(SSO_LOGIN)" = "1" ]; then \
		echo "==> aws sso login $(if $(AWS_PROFILE),--profile $(AWS_PROFILE),)"; \
		aws sso login $(if $(AWS_PROFILE),--profile $(AWS_PROFILE),); \
	fi
	@echo "==> AWS 身份检查"
	@$(if $(AWS_PROFILE),AWS_PROFILE=$(AWS_PROFILE),) aws sts get-caller-identity --output table

kubeconfig:
	AWS_REGION=$(REGION) $(if $(KUBECTL_AWS_PROFILE),AWS_PROFILE=$(KUBECTL_AWS_PROFILE),) aws eks update-kubeconfig --name $(CLUSTER_NAME) --region $(REGION) $(if $(EKS_ADMIN_ROLE_ARN),--role-arn $(EKS_ADMIN_ROLE_ARN),)

init:
	$(TF) init -reconfigure -backend-config=$(BACKEND_FILE) -input=false

fmt:
	$(TF) fmt -recursive

fmt-check:
	$(TF) fmt -check -recursive

validate: init
	$(TF) validate

plan: init
	@$(TF) fmt -check -recursive >/dev/null || echo "WARNING: 存在未执行 terraform fmt 的文件，建议先 make fmt"
	$(TF) plan -var-file=$(VAR_FILE) -out=$(PLAN_FILE)

apply: init
	@if [ ! -f "$(ROOT_DIR)/$(PLAN_FILE)" ]; then \
		echo "ERROR: 未找到计划文件 $(PLAN_FILE)，请先执行: make plan"; exit 1; \
	fi
	$(TF) apply $(PLAN_FILE)

output: init
	$(TF) output

preflight:
	AWS_REGION=$(REGION) CLUSTER_NAME=$(CLUSTER_NAME) "$(ROOT_DIR)/scripts/preflight.sh" $(K8S_VERSION)

postcheck:
	AWS_REGION=$(REGION) CLUSTER_NAME=$(CLUSTER_NAME) "$(ROOT_DIR)/scripts/postcheck.sh" $(K8S_VERSION)

# k8s 应用部署：CLUSTER_NAME 自动对应 k8s/clusters/<cluster_name>/
k8s-list:
	@$(MAKE) -C $(ROOT_DIR)/k8s list CLUSTER=$(CLUSTER_NAME)

k8s-render:
	@$(MAKE) -C $(ROOT_DIR)/k8s render CLUSTER=$(CLUSTER_NAME) APP=$(APP)

k8s-apply:
	@$(MAKE) -C $(ROOT_DIR)/k8s apply CLUSTER=$(CLUSTER_NAME) APP=$(APP)

destroy: init
	@echo "WARNING: 即将销毁 $(ENV_REL)（集群 $(CLUSTER_NAME) / $(REGION)）下全部 Terraform 管理的资源！"
	@if [ "$(FORCE)" = "1" ]; then \
		echo "FORCE=1：跳过交互确认（CI 模式）"; \
		$(TF) destroy -var-file=$(VAR_FILE) -auto-approve; \
	else \
		read -p "确认请输入环境名 $(ENV_REL): " confirm; \
		if [ "$$confirm" != "$(ENV_REL)" ]; then echo "已取消"; exit 1; fi; \
		$(TF) destroy -var-file=$(VAR_FILE); \
	fi
