#!/system/bin/sh
# 极光开机动画 · 软重启并显示自研动画（一次性，非常驻）
#
# 软重启不重走开机流程，bootanim 不会被自动拉起。后台等框架回来后调用 preview.sh
# 走「bind 真实路径 + service.bootanim.exit=0 + ctl.start bootanim」这条已验证通道，
# 播完自动解除；脚本本体立刻返回，不留常驻服务。
set +e
MOD=${0%/bin/softboot.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
get() { grep -E '^PRESET=' "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$1
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=$(get); case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac ;; esac

echo "[AuroraSoftBoot] 预设=$P"
( i=0
  while [ "$i" -lt 45 ]; do
    [ "$(getprop init.svc.zygote 2>/dev/null)" = "running" ] && [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    sleep 2
    i=$((i+1))
  done
  sleep 2
  sh "$MOD/bin/preview.sh" "$P" 8
) >/dev/null 2>&1 &
setprop ctl.restart zygote 2>/dev/null
echo "[AuroraSoftBoot] 已触发软重启，框架回来后自动播放一次 $P"
