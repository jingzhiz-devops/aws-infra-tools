# aws-infra-tools 根 Makefile：统一入口，按 ENV 参数委托到 envs/<env> 下的封装
#
# 用法：
#   make list                 列出全部环境目录
#   make help [ENV=prod/jp]   查看根命令 / 指定环境的完整命令
#   make plan ENV=prod/jp     等价于 make -C envs/prod/jp plan
#   make apply ENV=dev        等价于 make -C envs/dev apply
#
# 约定：ENV 为 envs/ 下的相对路径（即 Makefile 所在目录），如 dev、prod/usa、prod/jp。

SHELL := /bin/bash
ENV ?=

# 可直接透传到环境目录的目标（与 mk/env.mk 保持一致）
ENV_TARGETS := login kubeconfig init fmt fmt-check validate plan apply output preflight postcheck k8s-list k8s-render k8s-apply destroy

.DEFAULT_GOAL := help
.PHONY: help list $(ENV_TARGETS)

help:
	@if [ -n "$(ENV)" ]; then \
		if [ ! -f "envs/$(ENV)/Makefile" ]; then \
			echo "ERROR: 未知环境 '$(ENV)'（可用环境见 make list）"; exit 1; \
		fi; \
		$(MAKE) --no-print-directory -C envs/$(ENV) help; \
	else \
		echo "aws-infra-tools 统一入口：按 ENV 委托到 envs/<env> 下的封装"; \
		echo ""; \
		echo "用法："; \
		echo "  make list                    列出全部环境目录"; \
		echo "  make help ENV=prod/jp        查看指定环境的全部命令"; \
		echo "  make <target> ENV=<env>      在指定环境执行（等价于 make -C envs/<env> <target>）"; \
		echo ""; \
		echo "可用 target：$(ENV_TARGETS)"; \
		echo ""; \
		echo "可用环境："; \
		find envs -name Makefile -not -path '*/.*' | sed 's|/Makefile$$||' | sort | sed 's|^|  |'; \
	fi

list:
	@find envs -name Makefile -not -path '*/.*' | sed 's|/Makefile$$||' | sort

$(ENV_TARGETS):
	@if [ -z "$(ENV)" ]; then \
		echo "ERROR: 请指定 ENV=<环境目录>（例如 make $@ ENV=prod/jp；可用环境见 make list）"; exit 1; \
	fi
	@if [ ! -f "envs/$(ENV)/Makefile" ]; then \
		echo "ERROR: 未知环境 '$(ENV)'（可用环境见 make list）"; exit 1; \
	fi
	@$(MAKE) --no-print-directory -C envs/$(ENV) $@
