# 生产环境 - 美国东部区域（us-east-1 / N. Virginia）
# 用法：在本目录执行 make help，或仓库根目录执行 make -C envs/prod/use1 help
# 常用：make login / make plan / make apply / make kubeconfig / make preflight

ENV_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
ROOT_DIR := $(abspath $(ENV_DIR)../../..)
CLUSTER_NAME := prod-use1-cluster
REGION := us-east-1
K8S_VERSION := 1.36

# 本环境使用 new AWS experience 的 aws-infra-tools profile（aws login 会话）
AWS_PROFILE ?= aws-infra-tools
# kubectl 登录使用的 IAM User profile（仅可 AssumeRole 到集群管理 Role；凭证位于 ~/.aws/credentials）
KUBECTL_PROFILE ?= prod-use1-kubectl
# 集群管理访问：EKS Access Entry 映射的 IAM Role（Terraform: admin_role_name = prod-use1-cluster-admin）
EKS_ADMIN_ROLE_ARN ?= arn:aws:iam::632054408870:role/prod-use1-cluster-admin

include $(ROOT_DIR)/mk/env.mk
