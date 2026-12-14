# Nessus Docker 镜像（ARM64 + AMD64 · slim）

Nessus **10.12.7**（build R20088）的原生多架构 Docker 镜像：ARM64 与 AMD64 各一份 slim 镜像，
体积小、开箱即用；首次启动自动导入插件并编译。

| 架构 | Docker Hub 镜像 | 适用 | 压缩体积 | 本地镜像 |
|---|---|---|---|---|
| ARM64 | [`cx330zer0/nessus-arm64:slim`](https://hub.docker.com/r/cx330zer0/nessus-arm64) | Apple Silicon、ARM64 服务器 | 约 1.40 GB | 2.19 GB |
| AMD64 | [`cx330zer0/nessus-amd64:slim`](https://hub.docker.com/r/cx330zer0/nessus-amd64) | x86_64 服务器 / PC（Apple Silicon 上可用 Rosetta 运行） | 约 1.40 GB | 2.21 GB |

两个镜像的共同点：

- Nessus **10.12.7**，授权形态 `Nessus Scanner (SC)`，**不限制 IP**
- 插件集 `PLUGIN_SET=202612130850`（约 39.1 万个文件）
- 默认账号 **`admin` / `nessus@2026`**
- 首次启动自动导入内置 feed 并编译插件（约 10–15 分钟）；之后重启 20–40 秒就绪
- 容器内自带插件更新脚本 `/nessus/update_plugins.sh`

---

## 快速开始

### ARM64（Apple Silicon）

```bash
docker pull cx330zer0/nessus-arm64:slim
docker run -d --name nessus-arm64 -p 8835:8834 cx330zer0/nessus-arm64:slim
```

### AMD64（x86_64）

```bash
docker pull cx330zer0/nessus-amd64:slim
docker run -d --name nessus-amd64 -p 8836:8834 cx330zer0/nessus-amd64:slim
```

然后浏览器打开 `https://localhost:8835`（ARM64）或 `https://localhost:8836`（AMD64），
自签证书点「高级 → 继续前往」，用 `admin / nessus@2026` 登录。

等待首次启动完成：

```bash
# ARM64 把端口换成 8836 即为 AMD64
until curl -sk https://localhost:8835/server/status | grep -q '"code":200'; do sleep 10; done; echo READY
```

就绪后 `/server/status` 返回 `code:200`、`pluginSet:true`、`pluginData:true`。
之后再 `docker stop` / `docker start` 只需 20–40 秒。

---

## 更新插件

容器内自带 `/nessus/update_plugins.sh`（软链 `/usr/local/bin/nessus-update-plugins`）：

```bash
# 只读体检
docker exec -it nessus-arm64 /nessus/update_plugins.sh --check

# 用默认链接更新：下载 → 验签 → 停服 → 导入 → 写 feed 标记 → 起服 → 等编译
docker exec -it nessus-arm64 /nessus/update_plugins.sh

# 自定义链接（--sig-url 可省略，自动由 --url 推导）
docker exec -it nessus-arm64 /nessus/update_plugins.sh \
  --url "https://plugins.nessus.org/v2/nessus.php?f=all-2.0.tar.gz&u=<你的U>&p=<你的P>"

# 使用本地包（容器内下载不了时：宿主机下载后 docker cp 进去）
docker exec -it nessus-arm64 /nessus/update_plugins.sh \
  --file /tmp/all-2.0.tar.gz --sig /tmp/all-2.0.sig
```

AMD64 版把 `nessus-arm64` 换成 `nessus-amd64` 即可。完整参数与原理见各目录的 README。

---

## 目录结构

```
docker-arm64/    ARM64 版：Dockerfile.slim、setup_slim.sh、entrypoint_slim.sh、update_plugins.sh、fetch_assets.sh、README.md
docker-amd64/    AMD64 版：同上（安装包换成官方 ubuntu1604_amd64.deb）
```

每个目录都是自包含的：进入目录后 `bash fetch_assets.sh` 拉取大文件，再 `docker build`。

---

## 自行构建

仓库不包含大文件（`.gitignore` 已排除）：Nessus 安装包（73–76 MB）、`all-2.0.tar.gz`（1.1 GB）和签名。
各目录的 `fetch_assets.sh` 会下载并校验（deb 带 sha256 校验）。

```bash
git clone https://github.com/0xer0/nessus-docker.git
cd nessus-docker

# ARM64
cd docker-arm64
bash fetch_assets.sh
docker build --platform linux/arm64 -f Dockerfile.slim -t nessus-arm64:slim .

# AMD64
cd ../docker-amd64
bash fetch_assets.sh
docker build --platform linux/amd64 -f Dockerfile.slim -t nessus-amd64:slim .
```

构建约 4–10 分钟（不编译插件，编译发生在容器首次启动时）。

---

## 声明

本项目仅用于个人学习、测试与安全研究。Nessus 是 Tenable 的商业产品，商业环境请购买官方授权。
