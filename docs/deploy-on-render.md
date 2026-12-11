# 在 Render 上部署（Blueprint 一键流程）

完整操作步骤 + 已知坑位。

---

## 前置条件

- 一个 GitHub 账号
- 本仓库已推送到你的 GitHub（fork 或直接 push 都行）

---

## 操作步骤

### 1. 确认仓库在 GitHub 上

打开你的仓库，确认这些文件都在（尤其 CI 工作流）：

```
.github/workflows/ci.yml
Dockerfile
docker-entrypoint.sh
render.yaml
docker-compose.yml
Caddyfile
deploy.sh
verify.sh
servers.json
README.md
LICENSE
.gitignore
.gitattributes
.env.example
docs/how-to-push-to-github.md
docs/why-not-official-docs.md
```

### 2. 创建 Render 服务

1. 打开 https://dashboard.render.com/ 并登录
2. 左侧 **New → Blueprint**
3. **Connect a repository**，选你推上去的那个仓库
   （若列表里没有，点 **Configure account** 去授权 GitHub 权限）
4. Render 会自动读取 `render.yaml`，填好：
   - Name：`anisette-server`（可改）
   - Region：Singapore
   - Plan：Free
5. 点 **Apply** / **Create**

> Render 会先跑一次 GitHub Actions（CI 校验），
> 如果 CI 因为语法问题失败，Blueprint 创建会提示，可以点 **Manual Deploy** 重试。

### 3. 等构建完成

日志里应该看到类似：

```
Machine requires provisioning... done !
Your service is live 🎯
```

如果构建失败，常见原因：

| 报错 | 原因 | 解决 |
|------|------|------|
| `failed to resolve source metadata` | 拉不到上游 GHCR 镜像 | Render 临时网络问题，Manual Deploy 重试 |
| `no space left on device` | 构建层过大 | 上游镜像约 200MB，一般不会；重试 |
| `permission denied` on `/data` | 状态目录权限 | Dockerfile 里已 `chown 10001:10001`，如仍报错看日志 |

### 4. 拿到地址

```
https://anisette-server-xxxx.onrender.com
```

### 5. 验证

```bash
curl -s https://anisette-server-xxxx.onrender.com/v3/client_info
```

期望输出：

```json
{"client_info":"<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>","user_agent":"akd/1.0 CFNetwork/808.1.4"}
```

看到 `Windows` 就是对的。如果看到 `Android` 或 `Mac`，说明后端配错了。

---

## 三个必须知道的坑

### 坑 1：冷启动第一次连接会失败

**现象**：侧载报超时 / 连接错误，重试几次又好了。

**原因**：免费版实例 15 分钟无请求即休眠。唤醒要 30–60 秒，
但服务端 WebSocket 升级超时只有 **3 秒**（上游 `CLIENT_WAIT = 3s`）。
实例还没起来，握手就超时了。

**解决**：操作前先预热。

```bash
curl -s https://anisette-server-xxxx.onrender.com/v3/client_info
```

等它正常返回（约 30–60 秒）再连 SideStore。

> 想彻底消除这个问题：升级付费版就不会休眠。

### 坑 2：设备身份在手机本地，不在服务器

上游文档原文：

> V1 (`GET /`) uses the server's own persisted identity (`identity.json`)
> and does not share state with V3 clients.

| 客户端 | 身份存哪 | 免费版实例重建的影响 |
|--------|---------|---------------------|
| SideStore / AltStore（V3） | **手机本地**（`adi_pb` 由客户端保存并回传） | 无影响，不会掉登录 |
| 纯 V1 客户端（`GET /`） | 服务端 `/data/identity.json` | 每次冷启动重新向 Apple 注册设备 |

所以：

- 你用 SideStore/AltStore → **免费版完全够用，不用开 disk**；
- 你用 V1 方式 → 建议开付费版并在 `render.yaml` 启用 disk：

  ```yaml
  disk:
    name: anisette-data
    mountPath: /data
    sizeGB: 1
  ```

### 坑 3：Render 的 YAML 不做 shell 插值

`render.yaml` 里写 `value: 0.0.0.0:${PORT}` **不会生效**，
Render 会把 `${PORT}` 当字面量传给容器。

正确做法是本仓库采用的方案 —— 在 `docker-entrypoint.sh` 里求值：

```sh
if [ -n "${PORT:-}" ]; then
    ANISETTE_LISTEN="0.0.0.0:${PORT}"
else
    ANISETTE_LISTEN="${ANISETTE_LISTEN:-0.0.0.0:6969}"
fi
export ANISETTE_LISTEN
```

已本地实测三种场景（有 PORT / 无 PORT / 预设 LISTEN）全部正确。

---

## 内存够用吗

够。Render 免费版是 0.1 CPU / 512 MB，实测需求：

| 项目 | 占用 |
|------|------|
| Unicorn 单 guest 堆 | 16 MB（`HEAP_SIZE = 0x1000000`） |
| Unicorn 单 guest 栈 | 1 MB（`STACK_SIZE = 0x100000`） |
| 状态上限 | 3 MB（`MAX_STATE_BYTES`） |
| 并发预算 | 4 个 V3 session + 4 个 OTP worker |

512MB 有充足余量。0.1 CPU 也没问题——Unicorn 单次执行上限是 50M 指令或 5 秒，
侧载是低频操作。

---

## 客户端配置

拿到地址后，配置步骤见 [`../README.md`](../README.md) 第五节「客户端配置」。

要点复述：

1. SideStore → Settings → Anisette Servers → 填 `https://<服务名>.onrender.com`
2. Settings → User Customizations → 开启 Anisette Servers、**关闭 On-Device Anisette**
3. Settings → Anisette Client Configuration → Interactive → **Fetch** → **Save as Overrides**
4. 上一层 → **Reset adi.pb**
5. 彻底划掉 SideStore → 重开 → 登录

---

## 常见问题

### 一直报连接错误

先在浏览器打开 `https://<服务名>.onrender.com/v3/client_info`。
打不开就是 Render 服务本身的问题（看 Dashboard 的日志），
打得开就是客户端配置问题。

### Render 显示服务休眠 / 502

免费版正常现象。curl 预热一下就好。

### 想绑定自己的域名

Render 付费版支持自定义域名；免费版只能用 `*.onrender.com` 子域名。

### 能不能用 Render 部署 + 自己的域名 + Caddy HTTPS

可以，但相当于绕远路——Render 本身已经提供 HTTPS 和 `*.onrender.com` 域名了。
要完全控制域名和反代，用 VPS 方案（`docker-compose.yml` + `Caddyfile`）更直接。

---

## 参考

- Render Blueprint 规范：https://render.com/docs/blueprint-spec
- Render WebSocket 支持：https://render.com/docs/websocket
- 上游兼容性文档：https://github.com/fdkevin0/anisette-server-rs/blob/main/docs/compatibility.md
