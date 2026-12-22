# 开发环境
# 用法：在本目录执行 make help，或仓库根目录执行 make -C envs/dev help
# 常用：make login / make plan / make apply / make kubeconfig / make preflight

ENV_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
ROOT_DIR := $(abspath $(ENV_DIR)../..)
CLUSTER_NAME := dev-cluster
REGION := us-west-2
K8S_VERSION := 1.35

include $(ROOT_DIR)/mk/env.mk
