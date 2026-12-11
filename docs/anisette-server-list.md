# SideStore 的 servers.json 托管方案（GitHub Pages 加载不了时的替代）

## 先说结论：你可能根本不需要这个 json

`servers.json` 只是 **SideStore 服务器列表功能**（0.5.8+）用的。用途是：在一个下拉列表里列出多个可选的 anisette 服务器。

**你只有一台自建服务器 → 直接在 SideStore 里填地址就行，不需要任何 json、不需要 GitHub Pages。**

设置位置：

```
SideStore → Settings → 一直往下滑 → Advanced settings 分区
          → Anisette Servers → 在输入框直接填 https://<你的服务名>.onrender.com
```

⚠️ 菜单位置是社区踩坑高频点：
- ❌ 不在 `User Customizations` 里
- ❌ 不在 `Anisette Client Configuration` 里
- ✅ 在 **Settings 主页面往下划的 Advanced settings** 分区

填完直接用，**不需要 Refresh Servers**（那是给列表功能用的）。

---

## 为什么你的 GitHub Pages 加载不了

实测数据（2026-12-03）：

| 地址 | 状态 | 耗时 |
|---|---|---|
| `servers.sidestore.io/servers.json`（官方） | 200 | **12.0s** ⚠️ |
| `raw.githubusercontent.com/SideStore/anisette-servers@main/servers.json` | 200 | 1.0s |
| `cdn.jsdelivr.net/gh/SideStore/anisette-servers@main/servers.json` | 200 | 5.8s |
| `gcore.jsdelivr.net/gh/...` | 200 | 1.2s |
| `jsd.onmicrosoft.cn/gh/...`（jsDelivr 中国站） | 200 | **1.4s** ✅ |
| `jsdelivr.b-cdn.net/gh/...` | 200 | 1.8s |

**官方列表站点本身就要 12 秒**——就算不用 GitHub Pages，直接填官方列表 URL 在国内一样慢。

而 SideStore 拉列表的超时通常只有几秒，**12 秒必然超时**。

---

## 方案一：jsDelivr 加速（推荐，最快）

jsDelivr 会缓存 GitHub 仓库内容，国内走自己的节点。

### 步骤

1. 把 `servers.json` 放到你的 GitHub 仓库（比如 `WIMOIVES/iod`）根目录
2. 提交推送
3. 用下面任一地址（实测都通）：

```
https://cdn.jsdelivr.net/gh/<用户名>/<仓库名>@main/servers.json
https://fastly.jsdelivr.net/gh/<用户名>/<仓库名>@main/servers.json
https://gcore.jsdelivr.net/gh/<用户名>/<仓库名>@main/servers.json
https://jsd.onmicrosoft.cn/gh/<用户名>/<仓库名>@main/servers.json    ← 中国站，实测最快
https://jsdelivr.b-cdn.net/gh/<用户名>/<仓库名>@main/servers.json
```

4. 在 SideStore → Anisette Servers 里把列表 URL 填成上面那个

### 注意

- jsDelivr **有缓存**。改了 `servers.json` 后可能要等几分钟才生效。
  强制刷新加版本号：`@main/servers.json?v=2`（或用 commit hash 代替 `main`）。
- 仓库如果是 **private**，jsDelivr 拉不到——必须 public。
- jsDelivr 对单文件有 **20MB 限制**，json 这么小完全没问题。

---

## 方案二：Cloudflare Pages（自己的域名，可控性最高）

### 步骤

1. Cloudflare Dashboard → **Workers & Pages** → **Create** → **Pages**
2. **Connect to Git** → 选你的仓库
3. 构建设置：
   - **Framework preset**：`None`
   - **Build command**：留空
   - **Build output directory**：`/`（或放 json 的目录）
4. 部署后得到 `https://<项目名>.pages.dev`
5. json 地址：`https://<项目名>.pages.dev/servers.json`

优点：国内访问快、可绑自己的域名、无缓存问题（改完即时生效）、不依赖第三方。

---

## 方案三：Gitee Pages（完全国内）

1. Gitee 新建仓库 → 上传 `servers.json`
2. 仓库 → **服务** → **Gitee Pages** → 启动（需实名认证）
3. 地址：`https://<用户名>.gitee.io/<仓库名>/servers.json`

缺点：需实名；Pages 偶尔不稳定。

---

## 方案四：Vercel / Netlify

都是拖拽上传即可，几分钟出地址：

```bash
# Vercel
npx vercel deploy --prod

# Netlify
npx netlify deploy --prod --dir=.
```

---

## 方案五：贴到 Render 服务上（复用你已有的服务）

你已经有 Render 服务了，直接把 json 塞进容器或反代目录即可。

最简单：Caddy 加一个静态文件路由。

```caddyfile
ani.example.com {
    handle /servers.json {
        root * /srv
        file_server
    }
    handle {
        reverse_proxy anisette:6969
    }
}
```

然后在 compose 的 caddy 服务里挂载：

```yaml
  caddy:
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - ./servers.json:/srv/servers.json:ro   # ← 加这行
      - caddy-data:/data
      - caddy-config:/config
```

地址就是 `https://ani.example.com/servers.json` —— 和 anisette 服务同一个域名，不用额外域名。

---

## ⚠️ 关键：`kind` 字段必须填对

官方列表里有个 `kind` 字段，**它决定 SideStore 如何对待这个服务器**：

| kind | 数量 | 含义 | 对应实例 |
|------|------|------|----------|
| `0` | 17 | 旧式 / 通用 | `ani.sidestore.io`、`ani.npeg.us`、`Macley`… |
| `1` | **2** | **Windows ADI** | `win.ani.sidestore.io`、`ani.jkcoxson.com` |
| `2` | 3 | macOS ADI | `new.ani.sidestore.io`、`mac-ani.jkcoxson.com` |

**你的服务器是 Windows ADI（`--backend windows`），所以必须写 `"kind": 1`。**

```json
{
  "servers": [
    {
      "name": "我的自建 Anisette",
      "address": "https://ani.example.com",
      "kind": 1
    }
  ]
}
```

> 参考：GitHub 上有第三方 App 因为只定义了 `name`/`address` 两个字段，解析官方列表时抛 `UnrecognizedPropertyException` —— 说明 `kind` 是标准字段，客户端会严格校验。

---

## 官方文档的 json 格式（对照）

官方文档给的简化版**没有 `kind`**：

```json
{ "servers": [ { "name": "a", "address": "https://a.com" } ] }
```

但你现在用的 SideStore 0.7.0 已经支持 `kind` 了。**建议带上**——带上更准确，也不会被拒绝。

如果你的客户端对 `kind` 报错（旧版本），去掉即可。

---

## 完整操作清单（以 jsDelivr 为例）

```bash
# 1. 在你的仓库里放好 servers.json
cp servers.json <你的仓库目录>/

# 2. 提交推送
cd <你的仓库目录>
git add servers.json
git commit -m "add anisette servers list"
git push

# 3. 验证 CDN 能否拉到（等 1-2 分钟让 jsDelivr 缓存）
curl -s "https://jsd.onmicrosoft.cn/gh/<用户名>/<仓库名>@main/servers.json"
```

确认输出是你的 json 后，在 SideStore 里填这个地址。

---

## 一句话总结

| 场景 | 做法 |
|---|---|
| **只有一台自建服务器（你的情况）** | **直接在 Anisette Servers 输入框填地址，不用 json** |
| 想用列表功能 + GitHub 托管 | jsDelivr 加速，`https://jsd.onmicrosoft.cn/gh/<用户名>/<仓库>@main/servers.json` |
| 想要完全可控 | Cloudflare Pages，或塞进现有 Render 服务的 Caddy 路由 |
| 不想折腾 | 手动填地址，最快最稳 |

---

## 附：验证清单

部署完检查这几项：

```bash
# 1. json 能被访问且格式正确
curl -s "<你的列表地址>" | python -m json.tool

# 2. 你的服务器本身活着且身份正确
curl -s "https://<你的服务名>.onrender.com/v3/client_info"
# 期望看到 "Windows"
```

两边都 OK 再去 SideStore 里填。
