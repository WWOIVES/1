# 手动创建 Render Web Service（不用 Blueprint）

> 适用场景：你已经在 Render Dashboard 手动建了 Web Service，或者不想用 Blueprint。
> 本文档列出每个字段该填什么 —— **尤其是健康检查路径，填错会反复触发 Apple 设备注册**。

---

## ⚠️ 先看这个：健康检查路径必须手动填

Render 默认用 **TCP 探测**你的服务端口。这本身能通过，但有个隐患：

如果你把健康检查指向 `/`（V1 端点），Render 会**反复 GET `/`**。
而上游的 V1 worker 在首次请求时会执行 `runtime.provision()` —— **向 Apple 注册一个新设备**。

高频重复注册会触发 Apple 的风控，甚至影响你的 Apple ID。

**正确做法**：Health Check Path 填 `/v3/client_info`。

这个端点是纯查表返回（`backend.profile()`），不发起任何 Apple 请求、不依赖设备状态，
所以注册完成前就能通过，也不会产生额外流量。

---

## 创建时的字段清单

Render → **New → Web Service**（不要选 Blueprint）→ 选仓库 → 按下表填：

| 字段 | 填什么 | 说明 |
|------|--------|------|
| **Name** | `iod` 或任意 | 服务名，会成为 `xxx.onrender.com` 的前缀 |
| **Region** | `Singapore` | 离国内最近。注意：**创建后不能改** |
| **Branch** | `main` | |
| **Root Directory** | 留空 | |
| **Runtime** | `Docker` | **必须选 Docker**，否则 Render 会尝试原生运行时 |
| **Dockerfile Path** | `./Dockerfile` | 默认值，一般不用改 |
| **Docker Context** | `.` | 默认值 |
| **Instance Type** | `Free` | 0.1 CPU / 512 MB，够用 |
| **Health Check Path** | `/v3/client_info` | ⚠️ **创建后在 Settings 里改，见下方** |

### 为什么 Runtime 必须是 Docker

本项目不是 Node/Python 应用，没有 `package.json` 或 `requirements.txt`。
选原生运行时会导致构建直接失败。Docker 运行时会读根目录的 `Dockerfile`，
它 `FROM` 上游已构建好的镜像，所以构建很快。

---

## 创建后立刻补两项

### ① Health Check Path（关键）

**Settings → Health Checks → Edit → 填 `/v3/client_info` → Save Changes**

保存后 Render 会重新评估健康状态。

### ② Environment Variables

**Settings → Environment → Add Environment Variable**

| Key | Value | sync 状态 |
|-----|-------|-----------|
| `ANISETTE_STATE_DIR` | `/data` | 固定值 |
| `NO_PROXY` | `localhost,127.0.0.1` | 固定值 |
| `HTTPS_PROXY` | 留空 | 出现提示时再手填 |

> `HTTPS_PROXY` 平时留空即可 —— Render 在海外，直连 `gsa.apple.com` 通常没问题。
> 只有当日志显示设备注册超时时才需要填代理。

---

## 验证部署成功

### 看日志

**Logs** 标签页，应看到类似：

```
Listening on 0.0.0.0:10000; default backend=windows
```

### 测接口

```bash
curl -s https://<服务名>.onrender.com/v3/client_info
```

期望：

```json
{"client_info":"<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>","user_agent":"akd/1.0 CFNetwork/808.1.4"}
```

**看到 `Windows` 就是对的。** 如果看到 `Android` 或 `Mac`，说明 `--backend windows` 没生效。

### 测 V1

```bash
curl -s -D - -o /dev/null https://<服务名>.onrender.com/ | grep -i "^x-apple"
```

V1 首次调用会真的向 Apple 注册设备，慢一点是正常的（上游给了 35 秒超时）。

---

## 构建失败：`chmod: Operation not permitted`

**已修复**（旧版本 Dockerfile 有此 bug，务必更新仓库文件）。

**原因**：上游镜像 `anisette-server-rs` 的最后一层是 `USER 10001:10001`，
这个 USER 会被继承。而 `COPY` 进来的文件属主是 `root:root`，
于是以 10001 身份执行 `RUN chmod` 就会报：

```
chmod: changing permissions of '/usr/local/bin/docker-entrypoint.sh': Operation not permitted
```

**修复**：安装阶段显式切回 root，装完再切回 10001：

```dockerfile
USER root
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod 0755 /usr/local/bin/docker-entrypoint.sh
RUN mkdir -p /data && chown -R 10001:10001 /data && chmod 700 /data
USER 10001:10001
```

### 怎么确认你的仓库是最新版

看 Render 构建日志的这行：

```
#2 [internal] load .dockerignore
#2 transferring context: 2B done
```

- 显示 `2B` → 你的仓库**没有** `.dockerignore`，是旧版本，需要更新；
- 显示几十字节 → 已有 `.dockerignore`，是新版。

再看 `#4 [internal] load build context` 的 `transferring context` 大小：
旧版约 917B，新版约 2KB 左右（因为 `.dockerignore` 排除了 README 和 docs）。

**最可靠的办法**：直接看仓库里 `Dockerfile` 的内容，
确认开头是 `FROM` 之后紧跟着 `USER root`。

### 顺带一提：VPS 方案同样受影响

`docker-compose.yml` 现在也从本仓库的 `Dockerfile` 构建（为了带上 hex 补丁），
所以这个 `USER root` 的顺序要求对 Render 和 VPS 两条路都适用。

---

## 遇到 "Payment method required" 怎么办这是 **Render 对新账号的反滥用验证**，与你的代码、仓库、Dockerfile 都无关。

官方说明：免费版**不需要**信用卡，但部分新账号在创建服务时会被要求绑定一张卡做验证
（仅 $1 预授权，验证后立即退回，免费额度内不产生费用）。
**这个判定挂在账号上，与浏览器无关** —— 换浏览器、换网络都没用。

### 你的选择

**A. 绑卡（最省事）**

点页面上的 **Update Billing** → 加卡 → **Manual Deploy** → **Deploy latest commit**。

只有 $1 预授权，立即退回。免费额度内不会扣钱。
不用了随时可以在 Billing 页面移除支付信息。

**B. 不绑卡**

Render 官方建议的替代路径是手动创建（你已经这么做了），
但如果账号已被标记，Blueprint 和手动创建都可能被拦。

**C. 换平台**

需要能跑 Docker + 对外提供 HTTPS。注意 Render 免费版有 15 分钟休眠 + 冷启动问题，
换平台时优先选**不睡��**的：

| 平台 | 免费额度 | 休眠 | 绑卡 |
|------|---------|------|------|
| **自己的 VPS** | 无限制 | 无 | 不需要 |
| Koyeb | 有 | 1 小时 | 需要 |
| Fly.io | 有 | 短暂 | 需要 |
| Railway | $5 额度 | 短暂 | 需要 |

> **VPS 是唯一没有休眠、没有绑卡、没有流量限制的方案**，
> 而且本仓库的 `docker-compose.yml` + `Caddyfile` 就是为它准备的：
> ```bash
> git clone <你的仓库> && cd <仓库>
> bash deploy.sh ani.yourdomain.com
> ```

---

## 冷启动预热（每次操作前）

免费版 15 分钟无访问即休眠，唤醒约 30–60 秒。
但服务端 WebSocket 升级超时只有 **3 秒**（上游 `CLIENT_WAIT = 3s`），
所以**休眠后的第一次连接大概率失败**。

操作 SideStore 前先预热：

```bash
curl -s https://<服务名>.onrender.com/v3/client_info
```

等它正常返回再连 SideStore。

---

## 常见报错对照

| 日志/现象 | 原因 | 解决 |
|----------|------|------|
| `Payment method required` | 账号级反滥用验证 | 见上文「遇到 Payment method required」 |
| 构建失败，找不到 Dockerfile | Runtime 选成了原生 | 改成 Docker |
| `no such file or directory: anisette-server` | Dockerfile 路径不对 | Docker Build Context 填 `.`，Dockerfile Path 填 `./Dockerfile` |
| 健康检查一直失败 | 路径指向 `/` 触发 Apple 注册 | 改成 `/v3/client_info` |
| `Address already in use` | 端口写死 | 本项目 entrypoint 已自动读 `$PORT`，检查是否被手工改过 |
| 日志有 `403` 或签名错误 | 代理配置问题 | 清空 `HTTPS_PROXY` 后重试 |
| 首次请求超时 | 冷启动 | 等 30–60 秒，或先 curl 预热 |
