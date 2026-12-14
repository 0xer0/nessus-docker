#!/bin/bash
# =============================================================================
# nessus-update-plugins.sh — 在容器内更新 Nessus 插件库
#   Nessus 10.12.7 / SC 形态 / arm64 slim 镜像
#
# 用法（容器内以 root 执行）：
#   /nessus/update_plugins.sh            # 用默认链接 下载 → 验签导入 → 写标记 → 起服等编译
#   /nessus/update_plugins.sh --check    # 只读：当前状态 + 链接是否可用
#   /nessus/update_plugins.sh --url "<插件tar链接>" [--sig-url "<签名链接>"]
#                                        # 自定义链接；不给 --sig-url 时自动把 all-2.0.tar.gz 换成 all-2.0.sig
#   /nessus/update_plugins.sh --file /path/all-2.0.tar.gz --sig /path/all-2.0.tar.gz.sig
#   /nessus/update_plugins.sh --plugin-set 202612140247   # 手动指定 PLUGIN_SET
#   /nessus/update_plugins.sh --no-wait  # 导入并起服后立刻返回（不等编译）
#   PLUGIN_URL=... SIG_URL=... /nessus/update_plugins.sh  # 环境变量方式，效果同 --url/--sig-url
# =============================================================================
set -uo pipefail

PLUGIN_URL="${PLUGIN_URL:-https://plugins.nessus.org/v2/nessus.php?f=all-2.0.tar.gz&u=30ff1c5f54da280061fae73928e2d116&p=b26e6704dfe5a03634369799daaa9087}"
SIG_URL="${SIG_URL:-https://plugins.nessus.org/v2/nessus.php?f=all-2.0.sig&u=30ff1c5f54da280061fae73928e2d116&p=b26e6704dfe5a03634369799daaa9087}"
VERSION_URL="${VERSION_URL:-https://plugins.nessus.org/v2/plugins.php}"

NESSUS_ROOT=/opt/nessus
CLI=$NESSUS_ROOT/sbin/nessuscli
PLUG=$NESSUS_ROOT/lib/nessus/plugins
VAR=$NESSUS_ROOT/var/nessus
INC=$VAR/plugin_feed_info.inc
HIDDEN=$VAR/.plugin_feed_info.inc
LIBINC=$PLUG/plugin_feed_info.inc
STATE_VER=$VAR/.plugin_set.version
CACHE=/tmp/nessus-update-cache
TAR="$CACHE/all-2.0.tar.gz"
SIG="$CACHE/all-2.0.sig"
ADMIN_USER="${NESSUS_USER:-admin}"
ADMIN_PASS="${NESSUS_PASS:-nessus@2026}"
PORT="${NESSUS_PORT:-8834}"
BASE="https://127.0.0.1:$PORT"

MODE=update; NO_WAIT=0; TAR_OVERRIDE=""; SIG_OVERRIDE=""; PLUGIN_SET_OVERRIDE=""
CUSTOM_URL=""; CUSTOM_SIG_URL=""
while [ $# -gt 0 ]; do
  case "$1" in
    --check)        MODE=check; shift ;;
    --url|--plugin-url) CUSTOM_URL="$2"; shift 2 ;;
    --sig-url)      CUSTOM_SIG_URL="$2"; shift 2 ;;
    --file)         TAR_OVERRIDE="$2"; shift 2 ;;
    --sig)          SIG_OVERRIDE="$2"; shift 2 ;;
    --plugin-set)   PLUGIN_SET_OVERRIDE="$2"; shift 2 ;;
    --no-wait)      NO_WAIT=1; shift ;;
    -h|--help)      sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

# 自定义链接：--url 覆盖插件包链接；--sig-url 覆盖签名链接；只给 --url 时自动推导签名链接
if [ -n "$CUSTOM_URL" ]; then
  PLUGIN_URL="$CUSTOM_URL"
  case "$PLUGIN_URL" in
    *"all-2.0.tar.gz"*) SIG_URL="$(printf '%s' "$PLUGIN_URL" | sed 's/all-2\.0\.tar\.gz/all-2.0.sig/')" ;;
    *) SIG_URL="" ;;
  esac
fi
[ -n "$CUSTOM_SIG_URL" ] && SIG_URL="$CUSTOM_SIG_URL"

log(){ printf '[update-plugins] %s\n' "$*"; }
file_size(){ stat -c%s "$1" 2>/dev/null || echo 0; }
magic(){ head -c 4 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n'; }

current_ver(){
  sed -n 's/.*PLUGIN_SET[^"]*"\([0-9]*\)".*/\1/p' "$INC" 2>/dev/null | head -1
}

# 容器 PID1 是 tail，不会回收子进程 —— 停掉的 nessusd 会变成 zombie（defunct），
# pgrep 仍能匹配到它。所以这里只把「非 Z 状态」的进程算作存活。
nessus_alive(){
  ps -eo stat=,comm= 2>/dev/null | awk '($2=="nessusd"||$2=="nessus-service") && substr($1,1,1)!="Z" {f=1} END{exit(f?0:1)}'
}
stop_nessus(){
  /etc/init.d/nessusd stop >/dev/null 2>&1 || true
  local i=0
  while nessus_alive; do
    i=$((i+1))
    if [ "$i" -ge 30 ]; then pkill -9 -x nessusd 2>/dev/null; pkill -9 -x nessus-service 2>/dev/null; sleep 2; break; fi
    sleep 1
  done
  sleep 2
}

wait_ready(){
  local max="${1:-3600}" t=0 s code
  while [ "$t" -lt "$max" ]; do
    s=$(curl -sk -m 6 "$BASE/server/status" 2>/dev/null || true)
    code=$(printf '%s' "$s" | grep -o '"code":[0-9]*' | head -1)
    if [ "$code" = '"code":200' ] && printf '%s' "$s" | grep -q '"pluginSet":true' && printf '%s' "$s" | grep -q '"pluginData":true'; then
      return 0
    fi
    sleep 10; t=$((t+10))
  done
  return 1
}

show_status(){
  local s p
  s=$(curl -sk -m 6 "$BASE/server/status" 2>/dev/null || true)
  p=$(curl -sk -m 6 "$BASE/server/properties" 2>/dev/null || true)
  echo "  status   : $(printf '%s' "$s" | head -c 260)"
  echo "  props    : $(printf '%s' "$p" | head -c 200)"
  echo "  PLUGIN_SET(marker): $(current_ver)"
  echo "  plugin files: $(ls "$PLUG" 2>/dev/null | wc -l)"
}

check(){
  log "当前状态"
  show_status
  echo
  log "将使用的链接"
  echo "  tar: $PLUGIN_URL"
  echo "  sig: ${SIG_URL:-<未设置，请用 --sig-url 指定>}"
  echo
  log "链接可达性（HEAD）"
  echo "  tar: $(curl -sSI -m 25 -A Mozilla "$PLUGIN_URL" 2>/dev/null | grep -iE '^HTTP|^content-length|^x-feed-expiration' | tr '\r\n' '  ')"
  if [ -n "$SIG_URL" ]; then
    echo "  sig: $(curl -sSI -m 25 -A Mozilla "$SIG_URL" 2>/dev/null | grep -iE '^HTTP|^content-length|^x-feed-expiration' | tr '\r\n' '  ')"
  else
    echo "  sig: <未设置>"
  fi
  echo "  latest(plugins.php): $(curl -s -m 15 "$VERSION_URL" 2>/dev/null)"
}

# ------------------------------------------------------------------- check
if [ "$MODE" = check ]; then check; exit 0; fi

[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行（docker exec -u 0 ...）"; exit 1; }
[ -x "$CLI" ] || { echo "找不到 $CLI"; exit 1; }

mkdir -p "$CACHE"
OLD_VER="$(current_ver)"
log "更新前 PLUGIN_SET = ${OLD_VER:-<无>}"

# ------------------------------------------------------------------- 取包
if [ -n "$TAR_OVERRIDE" ]; then
  TAR="$TAR_OVERRIDE"
  [ -n "$SIG_OVERRIDE" ] && SIG="$SIG_OVERRIDE"
  [ -f "$TAR" ] || { echo "找不到 $TAR"; exit 1; }
  log "使用本地插件包: $TAR ($(file_size "$TAR") 字节, magic $(magic "$TAR"))"
  SIG="${SIG_OVERRIDE:-${TAR}.sig}"
else
  log "下载插件包: $PLUGIN_URL"
  if ! curl -fL --retry 3 --retry-delay 5 -C - -A Mozilla -o "$TAR" "$PLUGIN_URL"; then
    echo "插件包下载失败（容器内可能无法直连 plugins.nessus.org）"
    echo "   · 可在宿主机下载后： docker cp all-2.0.tar.gz 容器:/tmp/ && docker cp all-2.0.sig 容器:/tmp/"
    echo "   · 再运行： /nessus/update_plugins.sh --file /tmp/all-2.0.tar.gz --sig /tmp/all-2.0.sig"
    echo "   · 或设置代理： HTTPS_PROXY=http://host.docker.internal:PORT /nessus/update_plugins.sh"
    exit 1
  fi
  if [ -z "$SIG_URL" ]; then
    echo "未指定签名链接：自定义链接里没有 all-2.0.tar.gz 可自动推导，请加 --sig-url <签名链接>"
    exit 1
  fi
  log "下载签名: $SIG_URL"
  if ! curl -fL --retry 3 -A Mozilla -o "$SIG" "$SIG_URL"; then
    ALT=""
    case "$SIG_URL" in
      *"all-2.0.sig"*)         ALT="$(printf '%s' "$SIG_URL" | sed 's/all-2\.0\.sig/all-2.0.tar.gz.sig/')" ;;
      *"all-2.0.tar.gz.sig"*)  ALT="$(printf '%s' "$SIG_URL" | sed 's/all-2\.0\.tar\.gz\.sig/all-2.0.sig/')" ;;
    esac
    if [ -n "$ALT" ] && [ "$ALT" != "$SIG_URL" ]; then
      log "主签名链接失败，尝试备用: $ALT"
      curl -fL --retry 3 -A Mozilla -o "$SIG" "$ALT" || { echo "签名下载失败"; exit 1; }
      SIG_URL="$ALT"
    else
      echo "签名下载失败"; exit 1
    fi
  fi
fi
[ -f "$SIG" ] || { echo "找不到签名文件: $SIG"; exit 1; }

TSIZE=$(file_size "$TAR"); SSIZE=$(file_size "$SIG"); MK="$(magic "$TAR")"
log "tar: $TSIZE 字节 magic=$MK | sig: $SSIZE 字节"
[ "$TSIZE" -gt 100000000 ] || { echo "插件包体积异常($TSIZE)"; exit 1; }
case "$MK" in 1f8b*|23458917) ;; *) echo "无法识别的容器格式 magic=$MK"; exit 1 ;; esac
[ "$SSIZE" -ge 256 ] && [ "$SSIZE" -le 65536 ] || { echo "签名文件大小异常($SSIZE)"; exit 1; }

# ------------------------------------------------------------------- 停服
log "停止 nessusd ..."
stop_nessus
nessus_alive && { echo "nessusd 未能停止"; exit 1; }

# 备份现标记，失败可回滚
BK="$CACHE/backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BK"; for f in "$INC" "$HIDDEN" "$LIBINC"; do [ -f "$f" ] && cp -p "$f" "$BK/" 2>/dev/null; done
rollback_and_start(){
  log "回滚 feed 标记并重启服务"
  for f in "$INC" "$HIDDEN" "$LIBINC"; do b="$BK/$(basename "$f")"; [ -f "$b" ] && cp -p "$b" "$f" 2>/dev/null; done
  /etc/init.d/nessusd start >/dev/null 2>&1 || true
}

# ------------------------------------------------------------------- 导入
log "导入插件: nessuscli update <tar> <sig> ..."
if ! "$CLI" update "$TAR" "$SIG"; then
  echo "nessuscli update 失败"
  rollback_and_start
  exit 1
fi
log "导入完成，插件文件数: $(ls "$PLUG" | wc -l)"

# ------------------------------------------------------------------- 写标记
# 版本号优先级：--plugin-set 指定 > 现有 marker（保持与已装插件集一致）> plugins.php
NEW_VER="$PLUGIN_SET_OVERRIDE"
if [ -z "$NEW_VER" ]; then
  if [ -n "$OLD_VER" ]; then
    NEW_VER="$OLD_VER"
  else
    NEW_VER=$(curl -s -m 15 "$VERSION_URL" 2>/dev/null | tr -dc '0-9')
  fi
fi
[ -n "$NEW_VER" ] || NEW_VER="202612130850"
printf 'PLUGIN_SET = "%s";\nPLUGIN_FEED = "ProfessionalFeed (Direct)";\nPLUGIN_FEED_TRANSPORT = "Tenable Network Security Lightning";\n' "$NEW_VER" > "$INC"
cp -f "$INC" "$HIDDEN" 2>/dev/null || true
[ -d "$PLUG" ] && cp -f "$INC" "$LIBINC"
echo "$NEW_VER" > "$STATE_VER"
log "写入 PLUGIN_SET = $NEW_VER（三处 + 状态文件）"

# ------------------------------------------------------------------- 起服
log "启动 nessusd ..."
/etc/init.d/nessusd start >/dev/null 2>&1 || true
if [ "$NO_WAIT" -eq 1 ]; then
  log "--no-wait：已启动，编译在后台进行"; exit 0
fi

log "等待插件编译完成（首次可能 5–15 分钟）..."
if wait_ready 3600; then
  log "就绪"
else
  log "等待超时，请查看 /opt/nessus/var/nessus/logs/nessusd.messages"; exit 1
fi

# ------------------------------------------------------------------- 结果
TOK=$(curl -sk -m 8 -X POST "$BASE/session" -H 'Content-Type: application/json' \
        -d "{\"username\":\"$ADMIN_USER\",\"password\":\"$ADMIN_PASS\"}" 2>/dev/null \
      | grep -o '"token":"[^"]*"' | cut -d'"' -f4)
if [ -n "$TOK" ]; then
  R=$(curl -sk -m 10 "$BASE/server/properties" -H "X-Cookie: token=$TOK")
  echo "  server_build : $(printf '%s' "$R" | grep -o '"server_build":"[^"]*"' | cut -d'"' -f4)"
  echo "  nessus_type  : $(printf '%s' "$R" | grep -o '"nessus_type":"[^"]*"' | cut -d'"' -f4)"
  echo "  plugin_set   : $(printf '%s' "$R" | grep -o '"plugin_set":"[^"]*"' | cut -d'"' -f4)"
fi
log "完成"
