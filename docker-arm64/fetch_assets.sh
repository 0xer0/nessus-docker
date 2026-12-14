#!/bin/bash
# =============================================================================
# fetch_assets.sh — 下载构建所需的大文件（不入 git）
#   · Nessus-10.12.7-ubuntu1804_aarch64.deb （约 73 MB，sha256 已固定校验）
#   · all-2.0.tar.gz                        （约 1.1 GB，Tenable 加密容器）
#   · all-2.0.tar.gz.sig                    （分离签名）
# 用法： bash fetch_assets.sh
#       PLUGIN_URL=... SIG_URL=... bash fetch_assets.sh   # 换自己的插件源
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")"

DEB_URL="${DEB_URL:-https://www.tenable.com/downloads/api/v2/pages/nessus/files/Nessus-latest-ubuntu1804_aarch64.deb}"
PLUGIN_URL="${PLUGIN_URL:-https://plugins.nessus.org/v2/nessus.php?f=all-2.0.tar.gz&u=30ff1c5f54da280061fae73928e2d116&p=b26e6704dfe5a03634369799daaa9087}"
SIG_URL="${SIG_URL:-https://plugins.nessus.org/v2/nessus.php?f=all-2.0.sig&u=30ff1c5f54da280061fae73928e2d116&p=b26e6704dfe5a03634369799daaa9087}"
DEB="Nessus-10.12.7-ubuntu1804_aarch64.deb"
DEB_SHA256="0893f7111e2c4fa7c2c6ee8527ad2f9a7236138ee0aac915698273b6540a7b1f"

log(){ printf '[fetch] %s\n' "$*"; }
size(){ wc -c < "$1" | tr -d ' '; }

if [ ! -s "$DEB" ]; then
  log "下载 $DEB ..."
  curl -fL --retry 3 --retry-delay 5 -A Mozilla -o "$DEB.part" "$DEB_URL" || { rm -f "$DEB.part"; log "deb 下载失败"; exit 1; }
  mv -f "$DEB.part" "$DEB"
fi
if command -v shasum >/dev/null 2>&1; then SHA=$(shasum -a 256 "$DEB" | awk '{print $1}'); else SHA=$(sha256sum "$DEB" | awk '{print $1}'); fi
if [ "$SHA" != "$DEB_SHA256" ]; then
  log "deb sha256 不符: $SHA"
  log "Tenable 的 latest 链接可能已指向新版本；请把 DEB_URL 指向 10.12.7 的固定地址，或更新 Dockerfile.slim"
  exit 1
fi
log "deb 校验通过"

if [ "$(size all-2.0.tar.gz 2>/dev/null || echo 0)" -lt 100000000 ]; then
  log "下载 all-2.0.tar.gz（约 1 GB）..."
  curl -fL --retry 3 --retry-delay 5 -C - -A Mozilla -o all-2.0.tar.gz "$PLUGIN_URL" || { log "插件包下载失败"; exit 1; }
fi
if [ "$(size all-2.0.tar.gz.sig 2>/dev/null || echo 0)" -lt 256 ]; then
  log "下载 all-2.0.tar.gz.sig ..."
  curl -fL --retry 3 -A Mozilla -o all-2.0.tar.gz.sig "$SIG_URL" || { log "签名下载失败"; exit 1; }
fi

S=$(size all-2.0.tar.gz); G=$(size all-2.0.tar.gz.sig)
[ "$S" -gt 100000000 ] || { log "插件包体积异常: $S"; exit 1; }
MAGIC=$(head -c 4 all-2.0.tar.gz | od -An -tx1 | tr -d ' \n')
case "$MAGIC" in 1f8b*|23458917) ;; *) log "无法识别的容器 magic=$MAGIC"; exit 1 ;; esac
log "完成: deb=$DEB  tar=$S ($MAGIC)  sig=$G"
