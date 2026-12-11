#!/bin/sh
# 容器入口脚本。
#
# Render / PaaS 平台通过 PORT 环境变量告知实际监听端口，
# 但这些平台的 YAML 配置不做 shell 变量插值，所以在外部无法直接
# 拼出 "0.0.0.0:${PORT}"。这里在容器内做一次求值。
#
# 用法: docker run ... <镜像> [--backend windows]

set -e

# Render / PaaS 平台通过 PORT 环境变量告知实际监听端口。
# 若平台未注入 PORT，则回落到 6969。
if [ -n "${PORT:-}" ]; then
    ANISETTE_LISTEN="0.0.0.0:${PORT}"
else
    ANISETTE_LISTEN="${ANISETTE_LISTEN:-0.0.0.0:6969}"
fi
export ANISETTE_LISTEN

# state 目录：上游镜像已用 install -d -m 0700 -o anisette -g anisette 建好 /data。
# 运行时是 UID 10001（属主），mkdir 只会因目录已存在而失败 —— 用 -p 兜住。
# 如果挂载了持久卷导致目录不存在或属主不符，这里尽力创建，
# 真正需要修正权限时请在 Dockerfile 里以 root 身份处理。
mkdir -p "${ANISETTE_STATE_DIR:-/data}" 2>/dev/null || true

exec /usr/local/bin/anisette-server "$@"
