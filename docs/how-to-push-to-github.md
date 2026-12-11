# 推送到 GitHub 仓库

本目录已经是完整的 git 仓库，**提交已完成，工作区干净**，只差配置远程地址和认证。

当前状态：

```
分支：main
提交：8c0cc57 feat: 自建 anisette 服务器（Windows ADI 后端）
远程：未配置
```

---

## 方式一：SSH（推荐，已为你配好密钥）

### 第 1 步：在 GitHub 网页添加公钥

1. 打开 GitHub → 右上角头像 → **Settings**
2. 左侧 **SSH and GPG keys** → **New SSH key**
3. Title 随便填，比如 `anisette-server`
4. Key 粘贴下面这一整行（已复制到剪贴板的话直接粘贴）：

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEWk6M7228fFoMylo8rfnXjITVufrtTtt2YSK+NMGNRX workbuddy-anisette-server
```

5. 点 **Add SSH key**

> 公钥也存放在本机 `~/.ssh/id_ed25519_github.pub`，随时可查。
> 私钥 `~/.ssh/id_ed25519_github` 请勿外传、勿提交到任何仓库。

### 第 2 步：创建空仓库

1. 打开 https://github.com/new
2. **Repository name** 填 `anisette-server`（或你想要的名字）
3. **Public** / **Private** 按需选 —— 私有更稳妥
4. ⚠️ **不要勾选** "Add a README file"、"Add .gitignore"、"Choose a license"
   （本仓库已有这些文件，勾了会产生冲突）
5. 点 **Create repository**

### 第 3 步：关联并推送

```bash
cd <本目录>
git remote add origin git@github.com:<你的用户名>/anisette-server.git
git push -u origin main
```

推送成功的标志：

```
To github.com:<你的用户名>/anisette-server.git
 * [new branch]      main -> main
```

### 验证 SSH 认证是否生效

```bash
ssh -T git@github.com
# 成功时会返回：Hi <你的用户名>! You've successfully authenticated...
```

---

## 方式二：HTTPS + Personal Access Token

不想用 SSH 就走这条。

### 第 1 步：生成 Token

1. GitHub → 头像 → **Settings** → 左侧最下 **Developer settings**
2. **Personal access tokens** → **Tokens (classic)** → **Generate new token (classic)**
3. 填写：
   - Note：`anisette-server`
   - Expiration：90 days
   - **Scopes：只勾 `repo`**（其余不要勾）
4. 点 **Generate token**，复制那串 token（`ghp_...`，**只显示一次**）

### 第 2 步：创建仓库并推送

```bash
cd <本目录>
git remote add origin https://github.com/<你的用户名>/anisette-server.git
git push -u origin main
```

推送时会提示：

```
Username for 'https://github.com': <你的用户名>
Password for 'https://github.com': <粘贴 token，注意不是 GitHub 密码>
```

> GitHub 从 2021 年起已**彻底禁用密码认证**，只接受 token。

---

## 方式三：网页上传（不用命令行）

**要上传全部 16 个文件，一个都不能少。**

### 第 1 步：打包

在仓库的**上一级目录**（含 `anisette-server/` 的那层）执行：

```bash
cd ..
python -c "
import os, zipfile
src='anisette-server'; out='anisette-server-upload.zip'
skip_dirs={'.git','__pycache__'}; skip_files={'.env'}
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as z:
    for root,dirs,files in os.walk(src):
        dirs[:]=[d for d in dirs if d not in skip_dirs]
        for f in files:
            if f in skip_files: continue
            full=os.path.join(root,f)
            z.write(full, os.path.relpath(full, src))
print('OK')
"
```

生成 `anisette-server-upload.zip`，内含 16 个文件（已排除 `.git/` 和 `.env`）。

### 第 2 步：创建仓库并上传

1. 解压 `anisette-server-upload.zip` 到一个空文件夹；
2. 打开 https://github.com/new 创建空仓库
   （**不要勾选** "Add a README file" / "Add .gitignore" / "Choose a license"）；
3. 仓库页面点 **uploading an existing file**；
4. 把解压出来的**所有文件和文件夹**一起拖进网页（包括以点开头的那些）；
5. 填 commit message，点 **Commit changes**。

#### 必须上传的完整清单（16 个）

```
.env.example
.gitattributes
.gitignore
Caddyfile
Dockerfile
LICENSE
README.md
deploy.sh
docker-compose.yml
docker-entrypoint.sh
render.yaml
servers.json
verify.sh
.github/workflows/ci.yml          ← 少了它 CI 不会跑
docs/how-to-push-to-github.md
docs/why-not-official-docs.md
```

#### 三个容易踩的坑

**1. `.github/` 是以点开头的目录**

网页上传时它可能不显示在文件列表里。
解决：直接在网页 URL 栏把路径改成 `你的仓库名/.github/workflows/ci.yml`，
点 **Create new file**，粘贴内容提交。

**2. 隐藏文件（`.gitignore`、`.gitattributes`、`.env.example`）拖不进去**

GitHub 网页拖拽会跳过部分以点开头的文件。
解决：同样用 **Add file → Create new file**，在文件名框里直接输入
`.gitignore`（GitHub 会认），内容粘贴进去。

**3. `docs/` 子目录**

拖 `docs` 文件夹进去即可；如果没进去，就在网页上用
`你的仓库名/docs/how-to-push-to-github.md` 路径逐个新建。

#### 验证上传是否完整

上传完在仓库页面核对：

- 根目录应有 12 项（含 3 个点开头文件）
- `docs/` 下应有 2 个 `.md`
- ` .github/workflows/` 下应有 1 个 `ci.yml`

或者直接在仓库里搜 `ci.yml`，能搜到就说明工作流文件在。

> ⚠️ 网页上传不会保留 git 历史（本来就只有一次提交，无所谓），
> 但**确实无法触发 Fork 之外的自动构建**——不过 Actions 会在 push 时自动触发，网页上传同样算 push，所以 CI 照常会跑。

---

## 推完之后

### 让 CI 自动构建镜像

仓库自带的 `.github/workflows/ci.yml` 会在 push 到 `main` 时自动：

- 校验 shell / YAML 语法
- 构建 `linux/amd64` + `linux/arm64` 双架构镜像
- 推送到 `ghcr.io/<你的用户名>/anisette-server:latest`

查看进度：仓库 → **Actions** 标签页。

> GHCR 包默认是私有的。若要公开：
> 仓库 → **Packages** → 点对应包 → **Package settings** → **Change visibility** → Public。

### 用 Render 部署

1. 先把仓库 **Fork** 到你自己账号（Render 的 Blueprint 需要能访问你的仓库）
2. 打开 https://dashboard.render.com/ → **New → Blueprint** → 选这个仓库
3. Render 自动读 `render.yaml`，无需手填
4. 完成后得到 `https://<服务名>.onrender.com`

### 用自己的 VPS 部署

```bash
git clone git@github.com:<你的用户名>/anisette-server.git
cd anisette-server
bash deploy.sh ani.yourdomain.com
```

---

## 常见问题

### `Permission denied (publickey)`

SSH key 没加上 GitHub，或 config 没生效。排查：

```bash
ssh -v -T git@github.com 2>&1 | grep "Offering public key"
```

- 有输出 `Offering public key: ... id_ed25519_github` → 密钥在用，去 GitHub 确认已添加
- 完全没有 Offering → `~/.ssh/config` 没生效，检查 `IdentityFile` 路径

也可以直接指定密钥测试：

```bash
ssh -i ~/.ssh/id_ed25519_github -T git@github.com
```

### `remote origin already exists`

之前配过。改地址：

```bash
git remote set-url origin git@github.com:<你的用户名>/anisette-server.git
# 或先删再加
git remote remove origin
git remote add origin git@github.com:<你的用户名>/anisette-server.git
```

### `! [rejected] main -> main (fetch first)`

远程已有提交（比如在网页上创建仓库时勾了 README）。本地还没有远程历史，先同步：

```bash
git pull origin main --allow-unrelated-histories
# 解决可能的冲突后
git push -u origin main
```

### 推送时提示 `Permission denied` 但用的是 HTTPS

PAT 过期或 scope 不够。重新生成，确认勾了 `repo`。

### 想改仓库可见性

仓库 → **Settings** → **General** → 拉到最底 **Danger Zone** → **Change visibility**。

---

## 附：当前已为你做好的准备

- ✅ 本地 git 仓库已初始化，分支 `main`
- ✅ 首次提交已完成（15 个文件，1129 行）
- ✅ `.gitattributes` 强制 LF，避免 CRLF 导致 Linux 上脚本失效
- ✅ `.gitignore` 排除 `.env`、设备身份、证书等敏感文件
- ✅ SSH 密钥已生成：`~/.ssh/id_ed25519_github`
- ✅ `~/.ssh/config` 已配置 `github.com` 主机指向该密钥
- ✅ GitHub 主机密钥已加入 `known_hosts`，网络连通性验证通过

**只剩两步**：把公钥加到 GitHub 账号 → `git remote add` + `git push`。
