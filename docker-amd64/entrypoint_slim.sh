#!/bin/bash
# 首次启动：若插件库为空则从内置 feed 导入（约 1 分钟）+ 写标记 + 起 nessusd（首次编译约 3–6 分钟）
PLUG=/opt/nessus/lib/nessus/plugins
INC=/opt/nessus/var/nessus/plugin_feed_info.inc
FEED=/opt/feed/all-2.0.tar.gz
SIG=/opt/feed/all-2.0.tar.gz.sig
VER="${NESSUS_PLUGIN_SET:-202612130850}"
[ -s /opt/nessus/var/nessus/.plugin_set.version ] && VER="$(cat /opt/nessus/var/nessus/.plugin_set.version)"

n=$(ls "$PLUG" 2>/dev/null | wc -l)
if [ "$n" -lt 100 ] && [ -f "$FEED" ]; then
  echo "[entrypoint] 插件库为空($n)，从内置 feed 导入 ..."
  /opt/nessus/sbin/nessuscli update "$FEED" "$SIG" 2>&1 | tail -2
fi

printf 'PLUGIN_SET = "%s";\nPLUGIN_FEED = "ProfessionalFeed (Direct)";\nPLUGIN_FEED_TRANSPORT = "Tenable Network Security Lightning";\n' "$VER" > "$INC"
cp -f "$INC" /opt/nessus/var/nessus/.plugin_feed_info.inc
[ -d "$PLUG" ] && cp -f "$INC" "$PLUG/plugin_feed_info.inc"

/etc/init.d/nessusd start >/dev/null 2>&1
exec tail -f /dev/null
