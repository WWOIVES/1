# 从源码构建 anisette-server-rs，并打入 SideStore #1778 的 hex identifier 兼容补丁。
#
# 为什么不再复用上游官方镜像：
#   上游 ghcr.io/fdkevin0/anisette-server-rs 至今（v0.2.1 / main）没有修复
#   SideStore 的 hex identifier 问题（SideStore/SideStore#1778，open 未修）。
#   SideStore 0.6/0.7 的 V3 客户端把 16 字节 identifier 序列化成 32 位 hex，
#   而上游 Identifier::decode 严格要求标准 Base64 解码后正好 16 字节
#   （32 位 hex 会被解成 24 字节）→ 服务端回 InvalidIdentifier
#   → SideStore 显示 "anisette server returned http status -1"。
#   所以必须自己编译并打补丁，见 patch/apply_hex_fix.py。
#
# 代价：构建要联网拉 Rust 依赖和 Apple iTunes 安装包，比拉现成镜像慢。
#       Render 免费版首次构建可能需要 10~20 分钟。

# ───────────────────────── 构建阶段 ─────────────────────────
FROM rust:1.100.0-bookworm AS build

RUN apt-get update && apt-get install -y --no-install-recommends \
      cmake clang libclang-dev ninja-build ca-certificates curl p7zip-full python3 git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src

# ⚠️ tag 带 v 前缀（v0.2.1）。写成 0.2.1 会让 git clone --branch 直接失败。
ARG REPO=https://github.com/fdkevin0/anisette-server-rs.git
ARG REF=v0.2.1
RUN git clone --depth 1 --branch ${REF} ${REPO} .

# 关键：在编译前打 hex 兼容补丁。脚本做精确字符串替换，幂等，失败会明确报错。
COPY patch/apply_hex_fix.py /tmp/apply_hex_fix.py
RUN python3 /tmp/apply_hex_fix.py /src

# 只需要 windows 后端（adi-windows）与 import_itunes，
# 不构建 adi-android / adi-macos，省掉一大半编译时间。
RUN cargo build --locked --release \
      -p anisette-server -p adi-windows \
      --bin anisette-server --example import_itunes

# 准备 Windows CoreADI 资源：从 Apple 官方 iTunes 安装包中提取 CoreADI.dll
RUN mkdir -p /assets \
    && curl --disable --fail --location --proto '=https' --proto-redir '=https' \
      --connect-timeout 30 --max-time 180 --max-filesize 210000000 \
      --output /tmp/iTunes64Setup.exe \
      https://secure-appldnld.apple.com/itunes12/142-28289-20261026-6acff6c8-72eb-4045-84eb-fd35239ac645/iTunes64Setup.exe \
    && target/release/examples/import_itunes /tmp/iTunes64Setup.exe /assets/CoreADI.dll \
    && rm /tmp/iTunes64Setup.exe \
    && chmod 0755 /assets && chmod 0644 /assets/CoreADI.dll

# ───────────────────────── 运行阶段 ─────────────────────────
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --uid 10001 --create-home anisette \
    && install -d -m 0700 -o anisette -g anisette /data

COPY --from=build /src/target/release/anisette-server /usr/local/bin/anisette-server
COPY --from=build /assets /assets

ENV ANISETTE_STATE_DIR=/data

# 安装 entrypoint 需要 root（COPY 出的文件属主是 root:root）。
USER root
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod 0755 /usr/local/bin/docker-entrypoint.sh \
    && mkdir -p /data && chown -R 10001:10001 /data && chmod 700 /data

# 运行时切回非 root。状态目录属主已在上面对齐。
USER 10001:10001

# 构建期自检：确认 CoreADI.dll 已正确导入、windows 后端能加载。
# --check 只校验后端二进制文件，不发起网络请求、不访问状态目录，
# 所以放在构建阶段是安全的。后端不可用时 Render 构建会直接失败，
# 而不是等到部署后才发现服务起不来。
RUN anisette-server --check --backend windows

# 不写 EXPOSE：Render 通过 PORT 环境变量告知实际端口（默认 10000），
# entrypoint 会据此设置 ANISETTE_LISTEN。写死一个不同的端口可能让代理路由错位。

# Windows ADI 后端：2026-10 之后只有 Windows CoreADI + iTunes 身份
# 能通过 Apple 的 GrandSlam 校验，Android/Mac 身份会被拒（-80045 / 503）。
#
# entrypoint 会在容器内把 ANISETTE_LISTEN 求值为 0.0.0.0:${PORT}
# （Render 会注入 PORT；本地跑时回落到 6969）。
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["--backend", "windows"]
