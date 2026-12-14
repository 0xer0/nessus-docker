# Nessus AMD64 Docker 镜像（slim）

**linux/amd64（x86_64）** 的 Nessus 10.12.7 容器镜像。体积只有 **2.21 GB**（压缩约 1.4 GB），
一条 `docker run` 即可使用；内置首次启动自动导入插件并编译。

Apple Silicon 上也能通过 Rosetta 仿真运行本镜像（较慢，推荐直接用同仓库的 ARM64 版）。

- Docker Hub：<https://hub.docker.com/r/cx330zer0/nessus-amd64>
- 平台：`linux/amd64`（`uname -m` = `x86_64`）
- 版本：Nessus **10.12.7**（build R20088）
- 形态：`Nessus Scanner (SC)`，不限制 IP
- 默认账号：`admin` / `nessus@2026`

> ARM64 原生版（Apple Silicon 推荐）：<https://hub.docker.com/r/cx330zer0/nessus-arm64>

---

## 快速开始

```bash
docker pull cx330zer0/nessus-amd64:slim
docker run -d --name nessus-amd64 -p 8836:8834 cx330zer0/nessus-amd64:slim
```

浏览器打开 **http://localhost:8836** → 会跳转 **https://localhost:8836**（自签证书，点「高级 → 继续前往」），
用 `admin / nessus@2026` 登录。

首次启动需要 **约 10–15 分钟** 自动导入插件并编译（见下节）。观察进度：

```bash
docker logs -f nessus-amd64
# 或者轮询状态，返回 200 且 pluginSet=true 即就绪
until curl -sk https://localhost:8836/server/status | grep -q '"code":200'; do sleep 10; done; echo READY
```

就绪后状态类似：

```json
{"code":200,"detailed_status":{"engine_status":{"progress":100,"status":"ready"}},
 "pluginSet":true,"pluginData":true,"initLevel":4,"status":"ready"}
```

之后再 `docker stop` / `docker start` 只需 **20–40 秒** 即可恢复（编译好的插件库已保存在容器层里）。

### 镜像标签

| 标签 | 说明 |
|---|---|
| `cx330zer0/nessus-amd64:slim` | 主标签 |
| `cx330zer0/nessus-amd64:latest` | 同上（同一 digest） |
| `cx330zer0/nessus-amd64:10.12.7-slim` | 同上，带版本号 |

- digest：`sha256:684eb7a70c29672aa66af5ac93cfdb7dd118448343eae5467e6bbc6e0f0f5cae`
- 压缩下载约 1.40 GB；本地解压后镜像 2.21 GB；首次启动编译后容器层会再占用约 10 GB，请给 Docker 留够磁盘。

---

## 首次启动做了什么

镜像里**没有**预置插件库，只有 Nessus 主程序和一个 1.1 GB 的插件包。容器入口 `/nessus-entrypoint.sh` 在首次启动时：

1. 发现 `/opt/nessus/lib/nessus/plugins` 为空 → 用内置 `/opt/feed/all-2.0.tar.gz` + `.sig` 执行 `nessuscli update`（约 1.5 分钟）；
2. 写入三处 `plugin_feed_info.inc`（`PLUGIN_SET=202612130850`，`ProfessionalFeed (Direct)`）；
3. 启动 `nessusd`，编译 39 万个插件 → 载入；
4. 状态变为 `code:200 / pluginSet:true / pluginData:true`。

之后的启动会跳过导入和编译，直接起服务。

### 镜像信息

| 项 | 值 |
|---|---|
| 基础系统 | Ubuntu 20.04（amd64） |
| 安装包 | 官方 `Nessus-10.12.7-ubuntu1604_amd64.deb`（10.12.7 的 amd64 包） |
| 授权形态 | `Nessus Scanner (SC)` / `sc_scanner` / `ips=2147483647`（不限 IP） |
| 插件集 | `PLUGIN_SET=202612130850`，约 391,434 个文件 |
| 数据目录 | `/opt/nessus`（插件库 `/opt/nessus/lib/nessus/plugins`，状态 `/opt/nessus/var/nessus`） |
| 内置 feed | `/opt/feed/all-2.0.tar.gz` + `.sig` |
| Web 端口 | 容器内 8834 |

建议给 Docker 虚拟机分配 **≥ 8 GB 内存**，首次编译比较吃 CPU/内存。

> Apple Silicon（Rosetta 仿真）：首次启动可能偶发卡在日志 `WebServer service is running` 之后
> （连接 8836 无响应、CPU 很低）。`docker restart nessus-amd64` 一次即可继续编译；原生 x86_64 主机无此问题。

---

## 更新插件

容器内自带脚本 **`/nessus/update_plugins.sh`**（软链 `/usr/local/bin/nessus-update-plugins`）。

```bash
# 只读体检：当前状态 + 将使用的链接是否可用
docker exec -it nessus-amd64 /nessus/update_plugins.sh --check

# 用默认链接：下载 → 验签 → 停止 nessusd → 导入 → 写标记 → 起服 → 等编译
docker exec -it nessus-amd64 /nessus/update_plugins.sh

# 起服后立刻返回，不等编译结束
docker exec -it nessus-amd64 /nessus/update_plugins.sh --no-wait
```

### 自定义链接

```bash
# 只给插件包链接：签名链接自动推导（把 all-2.0.tar.gz 换成 all-2.0.sig，保留 u/p 参数）
docker exec -it nessus-amd64 /nessus/update_plugins.sh \
  --url "https://plugins.nessus.org/v2/nessus.php?f=all-2.0.tar.gz&u=<你的U>&p=<你的P>"

# 两个链接都自己给
docker exec -it nessus-amd64 /nessus/update_plugins.sh \
  --url "https://your-mirror/nessus/all-2.0.tar.gz" \
  --sig-url "https://your-mirror/nessus/all-2.0.sig"
```

### 本地包（容器内下载失败时用）

```bash
# 在宿主机先把插件包与签名下载好（约 1.1 GB + 1 KB）
curl -fL -o /tmp/all-2.0.tar.gz "https://plugins.nessus.org/v2/nessus.php?f=all-2.0.tar.gz&u=<你的U>&p=<你的P>"
curl -fL -o /tmp/all-2.0.sig    "https://plugins.nessus.org/v2/nessus.php?f=all-2.0.sig&u=<你的U>&p=<你的P>"

docker cp /tmp/all-2.0.tar.gz nessus-amd64:/tmp/
docker cp /tmp/all-2.0.sig    nessus-amd64:/tmp/

docker exec -it nessus-amd64 /nessus/update_plugins.sh \
  --file /tmp/all-2.0.tar.gz --sig /tmp/all-2.0.sig
```

### 参数一览

| 参数 | 说明 |
|---|---|
| `--check` | 只读：打印当前状态、将使用的链接与可达性，不做任何改动 |
| `--url <URL>`（别名 `--plugin-url`） | 自定义插件包链接 |
| `--sig-url <URL>` | 自定义签名链接；省略时自动由 `--url` 推导（需含 `all-2.0.tar.gz`），推导不出会提示必须显式指定 |
| `--file <路径>` + `--sig <路径>` | 使用本地文件，跳过下载 |
| `--plugin-set <数字>` | 手动指定写入的 `PLUGIN_SET`（默认沿用现有值） |
| `--no-wait` | 起服后立即返回，不等编译 |
| `-h` / `--help` | 帮助 |

也可以用环境变量：`PLUGIN_URL=... SIG_URL=... docker exec -it nessus-amd64 /nessus/update_plugins.sh`。优先级：命令行 > 环境变量 > 脚本内置默认链接。

### 脚本做了什么

1. `curl -C -` 断点续传下载 tar 与签名到 `/tmp/nessus-update-cache/`；
2. 校验：tar > 100 MB、容器魔数 `23458917`（Tenable 加密包）或 gzip、签名 256 B–64 KB；
3. 停止 `nessusd`（只认非僵尸进程；容器 PID1 是 `tail`，不回收子进程）；
4. 备份现有三处 feed 标记；
5. `nessuscli update <tar> <sig>`（10.12.5 起必须带分离签名）；失败自动回滚标记并重新起服；
6. 写三处 `plugin_feed_info.inc` 和版本状态文件 `/opt/nessus/var/nessus/.plugin_set.version`；
7. `/etc/init.d/nessusd start`，轮询 `/server/status` 直到 `code:200 && pluginSet:true && pluginData:true`（最长 60 分钟）；
8. 用 `admin` 登录 `/session`，打印 `server_build / nessus_type / plugin_set`。

补充说明：

- 签名链接下载失败时，脚本会在 `all-2.0.sig` ↔ `all-2.0.tar.gz.sig` 两种命名间自动重试；
- 容器入口每次启动都会重写 feed 标记，并优先读取 `.plugin_set.version`，所以脚本写入的版本号不会被改回去；
- **网络提示**：某些环境（宿主机开启 TUN 代理）下容器无法直连 `plugins.nessus.org`，脚本会报下载失败。此时请在宿主机下载后用上面的 `--file` 方式，或给容器配置可用代理；
- 如果插件源是 Tenable Essentials 授权凭据，服务端可能下发延迟快照（`plugin_feed_delay`），更新前可先 `--check` 看看体积/响应。

---

## 自行构建

仓库不包含三个大文件（`.gitignore` 已排除）：官方 deb（76 MB）、`all-2.0.tar.gz`（1.1 GB）、`all-2.0.tar.gz.sig`。

```bash
git clone https://github.com/0xer0/nessus-docker.git
cd nessus-docker/docker-amd64
bash fetch_assets.sh          # 下载 deb（sha256 校验）+ 插件包 + 签名
docker build --platform linux/amd64 -f Dockerfile.slim -t nessus-amd64:slim .
```

`fetch_assets.sh` 也支持 `PLUGIN_URL=... SIG_URL=...` 指定自己的插件源。构建约 4–10 分钟，不需要编译插件。

### 仓库文件

| 文件 | 说明 |
|---|---|
| `Dockerfile.slim` | 唯一的构建文件：Ubuntu 20.04 + 官方 amd64 deb + 内置 feed，不预编译插件 |
| `setup_slim.sh` | 构建期初始化：首启建库 → 创建 `admin` → `nessuscli fetch --security-center` 切 SC |
| `entrypoint_slim.sh` | 容器入口：插件库为空时导入内置 feed → 写标记 → 起 nessusd |
| `update_plugins.sh` | 容器内插件更新脚本（即 `/nessus/update_plugins.sh`） |
| `fetch_assets.sh` | 下载构建物料（deb、feed、sig）并校验 |
| `README.md` | 本文件 |

物料校验值：

```
Nessus-10.12.7-ubuntu1604_amd64.deb
  size   75921786        sha256 c5205f101905568e0babdf388a127e46adf4edc9a9d5d05fd22a94ed9f6cd196

all-2.0.tar.gz   (202612130850)
  size   1104334764      sha256 a28d2c957a13f006f967f4012b5d938f09e95b14ccf9254cb67f679668489d5a
all-2.0.tar.gz.sig
  size   1052            sha256 011055964e85da949589238a904366c14f0531755f28cfb984a7b9e2bf570c7f
```

---

## 常见问题

| 问题 | 说明 |
|---|---|
| 打开页面 503 / loading | 首次启动正在导入+编译插件，等 10–15 分钟，用 `docker logs -f nessus-amd64` 看进度 |
| 为什么镜像只有 2.21 GB，而别人的 Nessus 镜像十几 GB | 编译后的插件库（约 10 GB）在首次启动时才生成并保存在容器层，不打包进镜像 |
| 重启后又要编译？ | 只有 `docker rm` 重建容器才会重新编译；同一容器 `docker start` 20–40 秒就绪 |
| Apple Silicon 上首次启动卡住不动 | 日志停在 `WebServer service is running`、`curl localhost:8836` 无响应 → `docker restart nessus-amd64` 一次即可（Rosetta 仿真特有的偶发问题） |
| 忘记密码 / 改密码 | `docker exec -it nessus-amd64 /opt/nessus/sbin/nessuscli chpasswd admin` |
| 改端口 | 容器内固定 8834，改宿主机映射即可，例如 `-p 18836:8834` |
| 报 `no matching manifest` / `exec format error` | 本镜像只有 `linux/amd64`，ARM64 机器请用 `cx330zer0/nessus-arm64` |
| 容器内下载插件失败 | 宿主机下载后 `docker cp`，再用 `--file` / `--sig`（见上） |
| 容器被 OOM Kill（exit 137） | 首次编译内存峰值较高，给 Docker 虚拟机更多内存，或不要同时跑多个 Nessus |

---

## 声明

本项目仅用于个人学习、测试与安全研究。Nessus 是 Tenable 的商业产品，商业环境请购买官方授权。
