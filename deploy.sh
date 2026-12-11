#!/usr/bin/env bash
# 一键部署 anisette 服务器（Windows ADI 后端）
# 用法:  bash deploy.sh [你的域名]
#        不传域名则只部署明文 127.0.0.1:6969，不启用 Caddy。

set -euo pipefail

DOMAIN="${1:-}"
COMPOSE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/docker-compose.yml"

info()  { printf '\033[1;36m[信息]\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m[成功]\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33m[警告]\033[0m %s\n' "$*"; }
fail()  { printf '\033[1;31m[失败]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------- 0. 环境检查 ----------
command -v docker >/dev/null 2>&1 || fail "未找到 docker，请先安装 Docker Engine 24+ 并启动 dockerd"
command -v curl   >/dev/null 2>&1 || fail "未找到 curl"

docker info >/dev/null 2>&1 || fail "Docker 未运行或当前用户无权访问。请启动 dockerd 或把用户加入 docker 组：sudo usermod -aG docker \$USER"
docker compose version >/dev/null 2>&1 || fail "缺少 docker compose v2 插件，请安装 compose-plugin"

info "Docker 版本: $(docker --version)"
info "Compose 版本: $(docker compose version --short 2>/dev/null || echo 'unknown')"

# ---------- 1. 域名处理 ----------
cd "$(dirname "${COMPOSE_FILE}")"

if [ -n "$DOMAIN" ]; then
    # 校验域名格式
    if ! echo "$DOMAIN" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'; then
        fail "域名格式不合法: $DOMAIN"
    fi

    if [ ! -f Caddyfile ] || grep -q 'ani.example.com' Caddyfile; then
        info "写入域名到 Caddyfile..."
        sed "s/ani\.example\.com/${DOMAIN}/g" Caddyfile > Caddyfile.tmp && mv Caddyfile.tmp Caddyfile
        ok "Caddyfile 已更新为 ${DOMAIN}"
    else
        info "Caddyfile 已存在域名配置，跳过覆盖（如需重置请手工编辑）"
    fi

    # 提示 DNS
    warn "请确认 DNS 已有 A 记录指向本机公网 IP，否则 Let's Encrypt 签发会失败。"
    info "当前公网 IP: $(curl -fs --max-time 8 https://api.ipify.org 2>/dev/null || echo '获取失败')"
else
    warn "未提供域名，仅部署本机 127.0.0.1:6969 明文服务。"
    warn "SideStore 需要 HTTPS 才能跨网络访问，正式使用请带域名重新运行。"
fi

# ---------- 2. 代理配置（可选） ----------
if [ ! -f .env ]; then
    cat > .env <<'ENVEOF'
# 留空表示直连。国内 VPS 访问 gsa.apple.com 经常超时，建议填代理。
# 容器内要访问宿主机的代理，用 host.docker.internal 而不是 127.0.0.1。
HTTPS_PROXY=
HTTP_PROXY=
NO_PROXY=localhost,127.0.0.1
ENVEOF
    ok "已生成 .env 配置文件"
else
    info ".env 已存在，跳过生成"
fi

# ---------- 3. 拉取镜像 ----------
info "拉取镜像 ghcr.io/fdkevin0/anisette-server-rs:latest ..."
docker compose -f "$COMPOSE_FILE" pull || fail "镜像拉取失败，请检查网络或 GHCR 访问"
ok "镜像就绪"

# ---------- 4. 启动 ----------
info "启动服务..."
docker compose -f "$COMPOSE_FILE" up -d || fail "启动失败"
ok "容器已启动"

# ---------- 5. 等待就绪 ----------
info "等待首次向 Apple 注册设备身份（首次启动需要联网，可能要 30-60 秒）..."
READY=0
for i in $(seq 1 40); do
    if docker compose -f "$COMPOSE_FILE" exec -T anisette \
       /usr/local/bin/anisette-server --check --backend windows >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 2
done

if [ "$READY" -eq 1 ]; then
    ok "Windows ADI 后端二进制校验通过"
else
    warn "二进制校验未在预期时间内通过，请查看日志: docker compose logs -f anisette"
fi

# ---------- 6. 本地自检 ----------
info "本地接口自检..."
if curl -fs --max-time 10 http://127.0.0.1:6969/v3/client_info >/dev/null 2>&1; then
    ok "http://127.0.0.1:6969/v3/client_info 响应正常"
    echo "--- client_info ---"
    curl -fs --max-time 10 http://127.0.0.1:6969/v3/client_info 2>/dev/null | head -20
    echo "--------------------"
else
    warn "本地接口暂不可用，可能仍在初始化。请查看: docker compose logs -f anisette"
fi

# ---------- 7. 输出结果 ----------
echo
ok "部署完成"
echo
echo "常用命令:"
echo "  查看日志:   cd $(pwd) && docker compose logs -f anisette"
echo "  重启:       cd $(pwd) && docker compose restart anisette"
echo "  停止:       cd $(pwd) && docker compose down"
echo "  更新镜像:   cd $(pwd) && docker compose pull && docker compose up -d"
echo
if [ -n "$DOMAIN" ]; then
    echo "客户端填写的地址:  https://${DOMAIN}"
    echo "  （必须是无路径、无查询参数的根地址，SideStore 会自己拼 /v3/...）"
else
    echo "客户端填写的地址:  http://<VPS公网IP>:6969"
    echo "  注意：compose 里默认只绑 127.0.0.1，外网访问需要改成 \"6969:6969\" 并放行防火墙。"
fi
echo
echo "务必阅读 README.md 里的『客户端配置』章节——2026 年 10 月后必须同步 Windows 身份。"
