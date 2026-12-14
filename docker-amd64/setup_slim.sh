#!/bin/bash
# setup_slim.sh — 构建期只做：首启建库 → 建管理员 → 切 SC；不导入插件、不编译（留给首次启动）
set -uo pipefail
export PATH=/opt/nessus/sbin:/opt/nessus/bin:$PATH
ADMIN_USER="${NESSUS_ADMIN_USER:-admin}"
ADMIN_PASS="${NESSUS_ADMIN_PASS:-nessus@2026}"
log(){ printf '[setup-slim] %s\n' "$*"; }
top_status(){ curl -sk -m 5 https://127.0.0.1:8834/server/status 2>/dev/null | grep -o '"status":"[a-z-]*"' | tail -1; }
wait_ready(){
  local i s
  for i in $(seq 1 200); do
    s=$(top_status)
    case "$s" in '"status":"ready"'|'"status":"register"') return 0 ;; esac
    sleep 4
  done
  return 1
}
stop_all(){
  /etc/init.d/nessusd stop >/dev/null 2>&1 || true
  sleep 2; pkill -x nessusd 2>/dev/null || true; pkill -x nessus-service 2>/dev/null || true; sleep 2
}
chmod +x /etc/init.d/nessusd 2>/dev/null || true

log "1/3 first boot → init global.db"
/etc/init.d/nessusd start >/dev/null 2>&1
wait_ready || { log "first boot timeout"; tail -5 /opt/nessus/var/nessus/logs/nessusd.messages; exit 1; }
sleep 4; stop_all

log "2/3 add admin user"
if ! /opt/nessus/sbin/nessuscli lsuser 2>/dev/null | grep -qx "$ADMIN_USER"; then
  ok=0
  for try in 1 2 3 4 5 6 7 8 9 10; do
    printf '%s\n%s\ny\n\ny\n' "$ADMIN_PASS" "$ADMIN_PASS" | /opt/nessus/sbin/nessuscli adduser "$ADMIN_USER" >/tmp/adduser.log 2>&1
    if /opt/nessus/sbin/nessuscli lsuser 2>/dev/null | grep -qx "$ADMIN_USER"; then ok=1; break; fi
    sleep 6
  done
  [ "$ok" -eq 1 ] || { tail -5 /tmp/adduser.log; exit 1; }
  rm -f /tmp/adduser.log
fi

log "3/3 fetch --security-center → SC"
/opt/nessus/sbin/nessuscli fetch --security-center 2>&1 | tail -1 || true
sleep 6
pgrep -x nessusd >/dev/null 2>&1 || /etc/init.d/nessusd start >/dev/null 2>&1
wait_ready || { log "SC 未就绪"; exit 1; }
sleep 2
curl -sk -m 8 https://127.0.0.1:8834/server/properties; echo
stop_all
log "done (plugins 留给首次启动)"
