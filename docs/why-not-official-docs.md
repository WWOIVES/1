# 为什么不能用 SideStore 官方文档的方案

> 官方文档：https://docs.sidestore.io/docs/advanced/anisette
> 官方方案：fork [`Dadoum/anisette-v3-server`](https://github.com/Dadoum/anisette-v3-server) → Render 一键部署 → SideStore 里填 `https://xxx.onrender.com`

这套流程**在 2026 年 10 月之后已经不能完成登录了**。原因不是配置错了，而是 Apple 在服务端改了校验规则。

---

## 一、官方方案的原理

`anisette-v3-server` 做的是「伪装成 Mac 向 Apple 要一份设备凭据」：

```
SideStore ──请求──▶ anisette 服务器 ──▶ Apple gsa.apple.com
                    │                    （用 ADI 库生成机器凭据）
                    └──返回 X-Apple-I-MD 等头──▶ SideStore ──▶ Apple（登录）
```

关键在 `ADI`（Apple Device Identity）。Apple 登录时要求客户端携带一份「我是台什么设备的机器」证明，由 Apple 的 `CoreADI` 库生成。这个库是 Apple 官方二进制，各平台都有：

| 平台 | 文件 | 来源 |
|------|------|------|
| Android | `libCoreADI.so` + `libstoreservicescore.so` | Apple Music 安卓 APK |
| macOS | `adid`（Mach-O slice） | macOS 系统 |
| Windows | `CoreADI.dll`（PE） | iTunes 安装包 |

官方文档推的 `anisette-v3-server`，**只会自动下载并使用 Android 那份**。源码里写得很直白：

```d
auto apkData = get!(HTTP, ubyte)(
    "https://apps.mzstatic.com/content/android-apple-music-apk/applemusic.apk", http);
// 只解压 x86_64 / x86 / arm64-v8a / armeabi-v7a 四个 Android 架构
file.write(coreADIPath, apk.expand(dir["lib/" ~ architectureIdentifier ~ "/libCoreADI.so"]));
```

而且它硬编码的身份是 Mac：

```d
enum clientInfo = "<MacBookPro16,2> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>";
```

所以官方方案 = **Android ADI + Mac 身份**。

---

## 二、2026 年 10 月 Apple 改了什么

2026 年 10 月中旬起，Apple 在 **GSA（GrandSlam）登录链路**上加了身份白名单。这不是「某个接口改了」，而是**登录请求的 Client-Info / User-Agent 组合必须自洽且在允许列表内**。

社区实测结果（SideStore PR #1660 / #1683、AltStore issue #1828）：

| 身份组合 | 结果 |
|----------|------|
| Android ADI + Mac 身份（**官方方案**） | ❌ `-80045` / HTTP 503 |
| Android ADI + `com.apple.akd` | ❌ HTML 403（Apple 明确拒绝该标识配 Windows CoreADI） |
| 旧 Mac / Xcode 身份（`dt.Xcode` 等） | ❌ 被封 |
| **Windows CoreADI + iTunes 身份** | ✅ 通过 SRP 与受信任设备 2FA |

上游 `anisette-server-rs` 的兼容性文档把这条写得很直白：

> Since October 2026 GSA rejects Android-made anisette that claims a Mac (`-80045`) and answers an HTML 403 to Windows CoreADI anisette that names `com.apple.akd`. Windows CoreADI with the iTunes profile passes GrandSlam SRP and trusted-device 2FA.

---

## 三、本方案与官方方案的差异

| | 官方方案 | 本方案 |
|---|---|---|
| 服务端 | `Dadoum/anisette-v3-server`（D 语言） | `fdkevin0/anisette-server-rs`（Rust） |
| ADI 来源 | 自动下载 Apple Music APK | 官方镜像内置 **iTunes 的 `CoreADI.dll`** |
| 后端数量 | 仅 Android | Android / macOS / **Windows**（三个） |
| 默认身份 | `<MacBookPro16,2> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>` | `<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>` |
| User-Agent | — | `akd/1.0 CFNetwork/808.1.4` |
| 执行方式 | 原生 dlopen 调用 | Unicorn 模拟器跑 Apple 二进制 |
| 需要真机/Mac | 否 | 否 |
| 2026-10 后可用 | ❌ | ✅ |

**关键点：** 后端用的是 **Windows 的 `CoreADI.dll`（来自 iTunes 12.13.12.3）**，所以它生成的机器凭据在 Apple 眼里就是「一台 Windows 电脑」。必须同时让 HTTP 头也自称 Windows 身份——**headers 自称什么身份，ADI 数据就必须是什么身份**，两边严丝合缝才行。

---

## 四、三个后端的身份串（上游源码实测值）

从 `crates/adi-*/src/lib.rs` 直接提取：

```rust
// crates/adi-windows/src/lib.rs
pub const CLIENT_INFO: &str =
    "<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>";
pub const USER_AGENT: &str = "akd/1.0 CFNetwork/808.1.4";

// crates/adi-android/src/lib.rs
pub const CLIENT_INFO: &str =
    "<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.akd/1.0)>";
pub const USER_AGENT: &str = "akd/1.0 CFNetwork/978.0.7 Darwin/18.7.0";
```

### 注意 `<PC>` 前缀

**很多中文教程（包括部分 SideStore 排障文章）写的 Client Info 漏掉了 `<PC> ` 前缀**：

```
❌ 流传的写法（漏了 <PC>）：
   <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>

✅ 上游源码的真实值：
   <PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>
```

如果你要手动覆盖客户端身份，**用 `<PC> ` 开头的完整值**。

不过更省事的做法是**不要手动填**：客户端的 `/v3/client_info` 端点会直接返回服务器后端对应的正确身份，点 Fetch 拉下来存成 Overrides 即可。只有在客户端没有 Fetch 按钮的旧版本里才需要手打。

### Android 后端为什么也是 `<PC> <Windows;...>`？

这是上游特意做的兼容处理——Android 后端也伪装成 Windows 身份，只是把 `com.apple.iTunes` 换成了 `com.apple.akd`。但 **Apple 对 `com.apple.akd` + Windows CoreADI 会返回 HTML 403**，所以 Android 后端仍然不可用于登录，**只能用 `--backend windows`**。

---

## 五、那 macOS 后端呢

macOS 后端用 `macOS 26.7.1` 的 `adid`（x86_64 slice），发的是 `<MacBookPro16,2> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>` 这种 Mac 身份。

**它现在也被 Apple 拒了**（属于「旧 Mac/Xcode 身份」那一类）。而且它还有个额外限制：V3 协议下 macOS 后端**没有可用的 `X-Apple-I-MD-RINFO` 回退值**，必须由客户端转发 Apple finish-provisioning 响应里的该字段才能完成注册。标准 SideStore/AltStore 客户端不会转发，所以 macOS 后端实际上**不可用于 V3 客户端**。

结论：**Windows 是唯一可行后端。**

---

## 六、如果你仍想用官方文档的路径

技术上可行，但要绕过 Apple 的新校验，两种改法：

### 改法 1：改 `clientInfo` 常量（不够）

在 fork 的 `source/app.d` 里改：

```d
enum clientInfo = "<Android; 14; UQ1A.240205.004><com.apple.AuthKit/1 (com.apple.android.music/4.9.6)>";
```

这是 AltStore issue #1828 里社区试出来的 workaround，能缓解 `-80045`。但：

- 它仍是 **Android ADI**，Apple 的白名单策略随时可能继续收紧；
- 实测表现为**需要重试 5 次左右才成功一次**（`-36607` 错误），体验很差；
- 治标不治本。

### 改法 2：换成 Windows ADI（推荐）

把 `anisette-v3-server` 里的 Android 库换成 iTunes 的 `CoreADI.dll`。但 `anisette-v3-server` 是用 D 的 `libprovision` 直接 dlopen 调用 ADI 库的，只支持 **ELF** 格式；`CoreADI.dll` 是 **Windows PE** 格式，无法直接加载。

要在 `anisette-v3-server` 这条路上实现 Windows ADI，必须引入 PE 加载器 + Unicorn 模拟器——这正是 `anisette-server-rs` 已经做完的事。

**所以换用 `anisette-server-rs` 不是绕路，而是唯一干净的解法。**

---

## 七、一句话总结

> 官方文档停在 2024 年的世界：Android ADI + Mac 身份。
> Apple 在 2026 年 10 月封掉了这套组合，只有 **Windows CoreADI + iTunes 身份** 能过。
> `anisette-server-rs --backend windows` 是目前唯一现成可用的实现。

---

## 八、参考

- `fdkevin0/anisette-server-rs` `docs/compatibility.md` —— 上游兼容性说明
- `fdkevin0/anisette-server-rs` `crates/adi-windows/src/lib.rs` —— 身份串源码
- SideStore PR [#1660](https://github.com/SideStore/SideStore/pull/1660) —— 切换到 Windows 端点的修复
- SideStore PR [#1683](https://github.com/SideStore/SideStore/pull/1683) —— 强制 Windows + akd User-Agent
- AltStore issue [#1828](https://github.com/rileytestut/AltStore/issues/1828) —— `-80045` 排查与 workaround
- SideStore 官方文档 Anisette 章节 —— https://docs.sidestore.io/docs/advanced/anisette
