#!/usr/bin/env bash
# 部署后诊断脚本：检查容器状态、端口、后端二进制、接口响应、身份信息
# 用法:  bash verify.sh [服务器地址]
#        不传地址则检查本机 127.0.0.1:6969

set -uo pipefail

TARGET="${1:-http://127.0.0.1:6969}"
COMPOSE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/docker-compose.yml"

ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m  ✗\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*"; }
head1() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }

head1 "容器状态"
if docker compose -f "$COMPOSE_FILE" ps 2>/dev/null; then
    :
else
    warn "docker compose 不可用，跳过"
fi

head1 "后端二进制校验"
for backend in android macos windows; do
    if docker compose -f "$COMPOSE_FILE" exec -T anisette \
       /usr/local/bin/anisette-server --check --backend "$backend" 2>/dev/null; then
        ok "$backend 后端可用"
    else
        bad "$backend 后端校验失败"
    fi
done

head1 "接口连通性"
if [ "$TARGET" = "http://127.0.0.1:6969" ]; then
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$TARGET/v3/client_info" 2>/dev/null)
    if [ "$code" = "200" ]; then
        ok "本机 /v3/client_info 返回 200"
    else
        bad "本机 /v3/client_info 返回 ${code:-无响应}"
    fi
fi

code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$TARGET/v3/client_info" 2>/dev/null)
if [ "$code" = "200" ]; then
    ok "外部地址 $TARGET/v3/client_info 返回 200"
elif [ "$code" = "000" ]; then
    bad "无法连接 $TARGET（DNS、证书或防火墙问题）"
else
    bad "$TARGET/v3/client_info 返回 $code"
fi

head1 "身份信息"
echo "  /v3/client_info:"
curl -fs --max-time 15 "$TARGET/v3/client_info" 2>/dev/null | head -20 | sed 's/^/    /'
echo
echo "  V1 头（GET /）:"
curl -fs --max-time 15 -D - -o /dev/null "$TARGET/" 2>/dev/null \
  | grep -i "^x-apple\|^x-mme" | sed 's/^/    /'

head1 "结论"
CI=$(curl -fs --max-time 15 "$TARGET/v3/client_info" 2>/dev/null | tr -d '\r\n ')
if echo "$CI" | grep -qi "Windows"; then
    ok "客户端身份为 Windows —— 符合 2026-10 之后 Apple 的要求"
else
    warn "未检测到 Windows 身份。若返回的是 Android 或 Mac，请确认 --backend windows 生效"
fi
echo
echo "提醒：即使服务器正常，客户端还必须在 SideStore 里关闭 On-Device Anisette，"
echo "      并把 Client Info / User Agent 覆盖为 Windows 身份，否则会报 -80045 / 503。"
