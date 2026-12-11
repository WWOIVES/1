# 自建 Anisette 服务器

面向 **SideStore / AltStore 侧载** 场景，基于 GitHub 仓库 + Docker，一条命令部署。

> **TL;DR**
> ```bash
> git clone <你的仓库地址> && cd <仓库目录>
> bash deploy.sh ani.yourdomain.com     # VPS 部署
> ```
> 或者 fork 本仓库 → Render 控制台点 Blueprint → 自动部署，得到 `https://xxx.onrender.com`。

---

## 一、为什么不是最常见的 `anisette-v3-server`

> ⚠️ **SideStore 官方文档（https://docs.sidestore.io/docs/advanced/anisette）给的是 `Dadoum/anisette-v3-server` + Render，那套流程现在登录不了。**
> 官方文档停在 2024 年的方案：**Android ADI + 旧 Mac 身份**，而 Apple 在 2026 年 10 月已经封掉了这个组合。
> 完整分析见 **[`docs/why-not-official-docs.md`](docs/why-not-official-docs.md)** —— 强烈建议先读这篇。

2026 年 10 月中旬起，Apple 在 GSA 登录链路（GrandSlam）上收紧了客户端身份校验：

- Android ADI（`applemusic.apk` 里的 `libCoreADI.so`）**被直接拒绝**，报 `-80045` 或 HTTP 503；
- 旧的 Mac / Xcode 身份（`dt.Xcode`、旧 macOS 签名）同样不再被接受；
- 目前唯一稳定通过 GSA SRP 的是 **Windows CoreADI + iTunes 客户端身份**。

`anisette-v3-server` 恰好只提供 Android ADI，所以它现在必然失败。

本方案用的是 [`fdkevin0/anisette-server-rs`](https://github.com/fdkevin0/anisette-server-rs)：

- Rust 实现，V1 / V3 协议都支持；
- 内置三个后端：**android** / **macos** / **windows**，我们用 `windows`；
- 用 Unicorn CPU 模拟器直接跑 Apple 官方原生二进制（iTunes 的 `CoreADI.dll`），**不需要真机、不需要 Mac**；
- 官方 GHCR 镜像已内置全部后端二进制，`docker pull` 即可，不用自己编译。

---

## 二、仓库结构

```
.
├── Dockerfile              # Render / 任意 Docker 环境通用
├── docker-compose.yml      # VPS 部署（anisette + Caddy 自动 HTTPS）
├── Caddyfile               # 反代配置，自动签发 Let's Encrypt 证书
├── docker-entrypoint.sh    # 容器入口，处理 $PORT 求值
├── render.yaml             # Render Blueprint，一键部署
├── servers.json            # SideStore 自定义服务器列表
├── deploy.sh               # VPS 一键部署脚本
├── verify.sh               # 部署后诊断
├── .github/workflows/ci.yml # CI：语法校验 + 构建推送多架构镜像
├── docs/
│   └── why-not-official-docs.md  # 与 SideStore 官方文档方案的差异分析
└── LICENSE
```

---

## 三、部署到 GitHub 仓库

本仓库就是为「托管在 GitHub + 一键部署」设计的。三条路径：

```
              ┌─────────────────────────────────────────┐
              │  GitHub 仓库（fork 本仓库即可）           │
              └──────────────────┬──────────────────────┘
                                 │
        ┌────────────────────────┼────────────────────────┐
        │                        │                        │
   ┌────▼─────┐          ┌───────▼────────┐      ┌────────▼────────┐
   │  Render  │          │  GitHub Actions │      │  自己的 VPS     │
   │Blueprint │          │  构建推 GHCR    │      │ git clone +     │
   │ 点一下   │          │  镜像到自有仓库  │      │ docker compose  │
   └────┬─────┘          └───────┬────────┘      └────────┬────────┘
        │                        │                        │
        └────────────────────────┴────────────────────────┘
                                 │
              https://ani.yourdomain.com  或  https://xxx.onrender.com
```

### 步骤 1：创建仓库并推送

> **详细图文步骤见 [`docs/how-to-push-to-github.md`](docs/how-to-push-to-github.md)** —— 含 SSH 密钥添加、Token 认证、常见报错排查。

快速版（SSH）：

```bash
# 本地初始化
cd anisette-server
git init -b main
git add .
git commit -m "feat: 自建 anisette 服务器（Windows ADI 后端）"

# 关联你的 GitHub 仓库并推送
git remote add origin git@github.com/<你的用户名>/<仓库名>.git
git push -u origin main
```

> 用 HTTPS 推送时，GitHub 已不支持密码认证，需要 Personal Access Token（Fine-grained，勾 `repo` 权限）。
> 或者配置 SSH key 后用 `git@github.com:<用户名>/<仓库名>.git`。

### 步骤 2：选一条部署路径

#### 路径 A — Render（不用有服务器）

> **你已经在 Render 手动建过服务？** 直接看 **[`docs/deploy-on-render-manual.md`](docs/deploy-on-render-manual.md)**，
> 里面有逐字段的填法清单（含最容易漏的 Health Check Path）。
> 用 Blueprint 创建才继续往下看。

1. 在 GitHub 页面点 **Fork** 把仓库 fork 到你账号下；
2. 打开 [dashboard.render.com](https://dashboard.render.com/) → **New → Blueprint** → 选你 fork 的仓库；
3. Render 自动读 `render.yaml` 创建服务，无需手填任何字段；
4. 构建完成后得到 `https://<服务名>.onrender.com`；
5. 这个地址就是客户端要填的地址。

**Render 上必须注意的三件事：**

**① 冷启动第一次会失败，这是正常现象**

免费版实例 15 分钟无请求即休眠。唤醒需要 30–60 秒，而服务端 WebSocket 升级的超时只有 **3 秒**
（上游 `CLIENT_WAIT = 3s`），所以**休眠后的第一次连接大概率会超时失败**。

解决办法：**先发一个普通 HTTP 请求把实例唤醒，再让 SideStore 连接**：

```bash
curl -s https://<服务名>.onrender.com/v3/client_info
```

等到它正常返回 JSON（约 30–60 秒），再去 SideStore 里登录。侧载是低频操作，
每次操作前预热一次即可。

**② 设备身份存在手机本地，实例重建不会掉登录**

上游文档明确："V1 (`GET /`) uses the server's own persisted identity and does not share state with V3 clients."

也就是说 V3 客户端（SideStore/AltStore）的 `adi_pb` 状态由**手机**保存并回传，
服务端 `/data` 只存 V1 的 `identity.json`。

- **对 V3 客户端**：免费版没持久磁盘完全无所谓，实例重启不影响你已登录的设备；
- **对 V1 客户端**：每次冷启动会重新向 Apple 注册一个设备，频繁重注册可能触发风控。
  如果你用 V1 客户端，建议开付费版并在 `render.yaml` 里启用 `disk`（`mountPath: /data`）。

**③ 健康检查路径必须是 `/v3/client_info`，不能是 `/`**

Render 默认探测 TCP 端口（这没问题）。但如果你手动把 Health Check Path 指向 `/`，
每次探测都会触发一次 **V1 端点 → 向 Apple 注册设备**，高频重复注册会触发风控。
`/v3/client_info` 是纯查表返回，安全得多。

**④ Render 的 YAML 不做 shell 插值**

所以 `render.yaml` 里不能写 `${PORT}`，必须由 `docker-entrypoint.sh` 在容器内求值——
这一点已经处理好，不用改。

**另外**：免费版实例在**美国/新加坡机房**，访问 `gsa.apple.com` 通常没问题；
如果日志显示设备注册超时，可在 Render Dashboard 的 Environment 里填 `HTTPS_PROXY`。

> **新账号注意**：Render 对新账号有反滥用验证，可能弹出 "Payment method required"。
> 这是账号级判定（与浏览器无关），绑卡只是 $1 预授权、立即退回，免费额度内不扣钱。
> 不想绑卡就直接用 VPS 方案，见路径 C。

#### 路径 B — GitHub Actions 构建镜像 + 自己的 VPS

仓库自带的 `.github/workflows/ci.yml` 会在 push 到 `main` 时自动构建 **linux/amd64 + linux/arm64** 镜像并推到你自己的 GHCR：

```
ghcr.io/<你的用户名>/<仓库名>:latest
```

然后在 VPS 上：

```bash
# 改 docker-compose.yml 的 image 为你自己的镜像地址
docker compose pull
docker compose up -d
```

好处：镜像托管在自己账号下，不依赖上游项目是否长期维护；国内拉 GHCR 有时会卡，可以改用镜像加速。

#### 路径 C — 自己的 VPS（最稳定）

```bash
git clone https://github.com/<你的用户名>/<仓库名>.git
cd <仓库名>
bash deploy.sh ani.yourdomain.com
```

前置条件：VPS 装了 Docker Engine 24+、域名 A 记录指向 VPS 公网 IP、放行 80/443。

```bash
curl -fsSL https://get.docker.com | sh
sudo systemctl enable --now docker
```

`deploy.sh` 会：检查环境 → 写入域名到 Caddyfile → 生成 `.env` → 拉镜像 → 启动容器 → 等待设备注册 → 接口自检。

**验证：**

```bash
bash verify.sh https://ani.yourdomain.com
```

正常应看到：

```
== 身份信息 ==
  /v3/client_info:
    { "client_info": "<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>",
      "user_agent": "akd/1.0 CFNetwork/808.1.4" }
```

**关键是看到 `Windows` 字样**，这是 2026-10 之后能否登录成功的分水岭。

### 步骤 3：让 SideStore 认你的服务器（可选）

> **只有一台自建服务器的话，这一步可以完全跳过** ——
> 直接在 SideStore → Settings → **Advanced settings** → Anisette Servers 的输入框里
> 填 `https://ani.yourdomain.com` 即可，不需要任何 json 文件、不需要 GitHub Pages。
> `Refresh Servers` 是列表功能专用的。

想让多台设备共用一个服务器列表，把 `servers.json` 改好地址后放到可公开访问的地方：

```json
{
  "servers": [
    {
      "name": "我的自建 Anisette (Windows ADI)",
      "address": "https://ani.yourdomain.com",
      "kind": 1
    }
  ]
}
```

**`kind` 字段别漏**：`0` = 旧式/通用，`1` = **Windows ADI**（本方案用这个），
`2` = macOS ADI。客户端会严格校验这个字段。

托管方式（国内访问 GitHub Pages 常常加载失败）：

| 方式 | 地址格式 | 实测耗时 |
|---|---|---|
| **jsDelivr 中国站**（推荐） | `https://jsd.onmicrosoft.cn/gh/<用户名>/<仓库>@main/servers.json` | 1.4s |
| jsDelivr 主站 | `https://cdn.jsdelivr.net/gh/<用户名>/<仓库>@main/servers.json` | 5.8s |
| jsDelivr Fastly | `https://fastly.jsdelivr.net/gh/<用户名>/<仓库>@main/servers.json` | 3.8s |
| jsDelivr GCore | `https://gcore.jsdelivr.net/gh/<用户名>/<仓库>@main/servers.json` | 1.2s |
| Cloudflare Pages | `https://<项目名>.pages.dev/servers.json` | 快 |

> 官方列表站点 `servers.sidestore.io` 实测要 **12 秒**，在国内大概率超时——
> 这就是直接用官方列表失败的原因。

注意 jsDelivr 有缓存，改完 `servers.json` 可能要等几分钟才生效（可加 `?v=2` 强制刷新）。
仓库必须 **public**，jsDelivr 拉不到私有仓库。

完整方案与更多托管方式见 [`docs/anisette-server-list.md`](docs/anisette-server-list.md)。

---

## 四、国内 VPS 的代理配置

VPS 直连 `gsa.apple.com` 经常超时，导致设备注册失败。编辑 `.env`：

```bash
HTTPS_PROXY=http://host.docker.internal:7890
HTTP_PROXY=http://host.docker.internal:7890
NO_PROXY=localhost,127.0.0.1
```

注意：

- 必须用 `host.docker.internal`，**不能用 `127.0.0.1`**——在容器里 `127.0.0.1` 指向容器自己；
- 宿主机上的代理软件需要监听 `0.0.0.0` 或至少允许来自 Docker 网桥的连接（Clash 用户要开 `allow-lan: true`）；
- `NO_PROXY` 里**不要**加 `gsa.apple.com`，否则流量绕过代理直接连 Apple 然后超时。

改完重启：

```bash
docker compose up -d
```

---

## 五、客户端配置（关键步骤，容易漏）

顺序不能乱：**先换服务器 → 再关 On-Device → 再配身份 → 最后登录**。

### SideStore（iOS）

1. **Settings → Anisette Servers**
   - 填入 `https://ani.yourdomain.com`（或 Render 的 `https://xxx.onrender.com`）
   - 地址必须是**根地址，不带路径、不带查询参数**（SideStore 自己拼 `/v3/...`）
   - 想用列表功能就导入本仓库的 `servers.json`（改好地址后放到任意可公开访问的地方，例如 GitHub Pages）：
     ```json
     { "servers": [ { "name": "我的服务器", "address": "https://ani.yourdomain.com" } ] }
     ```
   - 建议**关闭自动轮换（Enable Auto Rotation）**，避免它自动切到公共服务器

2. **Settings → User Customizations**
   - 开启 **Anisette Servers**（默认不显示这个选项）
   - 关闭 **On-Device Anisette**
   - 手机本地生成的是 Android 身份，Apple 不认

3. **Settings → Anisette Client Configuration**
   - 切到 **Interactive** 标签，点 **Fetch** 从你的服务器拉取身份
   - 再点 **Save as Overrides**
   - 如果你的版本没有 Fetch 按钮，手动填这两行（**注意 `<PC> ` 前缀不能少**，见 `docs/why-not-official-docs.md`）：
     ```
     Client Info : <PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>
     User Agent  : akd/1.0 CFNetwork/808.1.4
     ```
   - 如果之前用过旧身份，先切到 **Raw JSON** 标签把旧覆盖清空，否则会挡住 Fetch

4. 返回上一层，点 **Reset adi.pb**
   - 只清本地 Anisette 缓存，**不会动已安装的应用**

5. **彻底划掉 SideStore 再重新打开**，然后 Settings → Sign in with Apple ID 登录

### AltStore（Windows / macOS 客户端）

1. Settings → Remote AltServer → Custom，填 `https://ani.yourdomain.com`
2. 若有 Anisette 身份覆盖选项，填上面那组 Windows 值
3. 完全退出 AltServer 再启动

> **核心原则：headers 自称是什么身份，Anisette 数据就必须是什么身份。**
> 服务器返回 Windows 身份，客户端也必须用 Windows 身份，两边必须严丝合缝。混搭会导致 -80045。

---

## 六、常见报错排查

### 登录报 `-80045` 或 HTTP 503

这是 2026-10 之后最典型的问题。按顺序排查：

1. `curl https://你的域名/v3/client_info` 看返回的是不是 `Windows` 身份 → 不是就是后端配错了，检查 `--backend windows`；
2. 客户端的 Client Info / User Agent 有没有覆盖成 Windows 值；
3. 服务器和客户端身份不一致 → 重新 Fetch + Save as Overrides + Reset adi.pb；
4. 老版本 SideStore 本身不支持 v3 → 升级到 0.6.0 以上。

### 提示 503 / "could not connect to iCloud"，弹出的 HTML 里带 503

**这通常不是失败**，而是身份校验已通过、Apple 登录服务器在限流。

- **收手等 30–60 分钟再重试**，别连着猛点登录，连续重试会直接撞风控；
- 登录按钮只点一次，狂点反而更糟；
- 如果弹出的 HTML 里含 503 和 Apple 字样，等一会儿重试即可。

### 验证码收不到 / 选短信验证报 403

Apple 的 `/auth/verify/phone` 短信验证端点会**拒绝 Windows 身份的 `X-Mme-Client-Info` 头**（返回 403），这是已知限制。

绕法：

- 验证方式优先选 **Apple Devices（受信任设备）**，而不是短信；
- 或者在 2FA 页面让客户端回退成 Mac 身份（新版 SideStore / SideInstaller 已内置该回退逻辑）；
- 自建服务器无法绕开这个限制，它属于 Apple 服务端行为。

### 首次启动时设备注册失败 / 日志报超时

多半是 VPS 连不上 `gsa.apple.com`。按第四节配代理。

### Render 构建失败：`chmod: Operation not permitted`

**旧版 Dockerfile 有此 bug，已修复。** 根因：上游镜像最后一层是 `USER 10001:10001`
（会被继承），而 `COPY` 出的文件属主是 `root:root`，非 root 无法 chmod。

**解决办法：把仓库文件更新到最新版**，然后 Render → **Manual Deploy** → Deploy latest commit。

确认是否已更新：看 Render 构建日志里

```
#2 [internal] load .dockerignore
#2 transferring context: 2B done
```

显示 `2B` 说明还是旧版（没有 `.dockerignore`）；新版会显示几十字节。
最可靠的办法是直接看仓库里的 `Dockerfile`，`FROM` 后面应该紧跟 `USER root`。

详细排查见 [`docs/deploy-on-render-manual.md`](docs/deploy-on-render-manual.md)。

> 注意：这个问题**只影响 Render**。`docker-compose.yml` 用的是本仓库的 Dockerfile
> 构建（含 hex 补丁），与 Render 走同一套构建逻辑，VPS 方案同样需要保证
> `USER root` 出现在 `chmod` 之前。

### 容器起不来，报状态目录权限错误

容器以 UID 10001 运行，状态目录要求 `0700`：

- 用**命名卷**（本方案的默认）→ 没问题，卷会自动继承属主；
- 如果你改成了宿主机 bind mount，必须手动修：
  ```bash
  sudo mkdir -p /opt/anisette/data
  sudo chown 10001:10001 /opt/anisette/data
  sudo chmod 700 /opt/anisette/data
  ```

### 账号被锁（Lockout）

大量用户共用同一台 anisette 服务器（尤其 v1 协议）会触发 Apple 安全机制。

- 本方案用 v3，且是自己独占的服务器，风险很低；
- 仍然**建议用单独的备用 Apple ID 账号**，不要用主账号；
- 登录时只点一次按钮。

### Caddy 签不出证书

- 确认域名 A 记录已生效：`dig +short ani.yourdomain.com`
- 确认 80/443 在安全组和系统防火墙都放行
- 查看日志：`docker compose logs caddy`

### Render 免费版唤醒后第一次请求很慢

免费实例休眠导致。`curl` 预热一次即可，或直接重试。

---

## 七、常用运维命令

```bash
cd <仓库目录>

docker compose logs -f anisette        # 看日志
docker compose restart anisette        # 重启
docker compose pull && docker compose up -d   # 更新镜像
docker compose down                    # 停止（保留数据卷）
docker compose down -v                 # 停止并删除身份 —— 会丢失设备身份，慎用
```

备份设备身份（保留 `identity.json`，避免重建后重新注册）：

```bash
docker run --rm -v anisette-data:/data -v "$PWD":/backup alpine \
  tar czf /backup/anisette-identity-backup.tar.gz -C /data .
```

---

## 八、端口对照

| 端口 | 用途 | 是否公网开放 |
|------|------|--------------|
| 6969 | anisette 服务本体 | **否**，只绑 127.0.0.1 |
| 80 | Caddy HTTP | 是（用于证书签发与跳转） |
| 443 | Caddy HTTPS | 是，SideStore 访问这个 |

---

## 九、参考

- `fdkevin0/anisette-server-rs` —— 本方案的服务端，Windows/macOS/Android 三后端
- `Dadoum/anisette-v3-server` —— 仅 Android ADI，2026-10 后已不可用于登录
- `SideStore/omnisette-server` —— 官方 omnisette，同样受限于 Android ADI
- SideStore PR #1660 / #1683 —— Apple 身份收紧的修复记录
- SideStore 官方文档 Anisette 章节 —— https://docs.sidestore.io/docs/advanced/anisette

---

## 十、许可与合规提示

- 本仓库代码 MIT；运行时镜像内的组件许可各异，详见 `LICENSE` 与上游 `THIRD_PARTY_NOTICES.md`；
- 镜像内含 Apple 官方二进制（iTunes `CoreADI.dll`、Apple Music APK、`adid`），这些属于 Apple 各自的许可条款，请自行确认使用范围；
- anisette 数据只用于向 Apple 证明设备身份，**你的 Apple ID 密码始终直接发给 Apple，不会经过这台服务器**；
- 建议使用单独的备用 Apple ID，避免账号风险。

