#!/system/bin/sh
# 极光开机动画 · 软重启并显示自研动画（一次性，非常驻）
#
# 软重启不重走开机流程，bootanim 服务不会被自动拉起，所以先设置调试属性，
# 再在后台等 zygote 回来后手动 ctl.start bootanim 播一次。脚本本体立刻返回，
# 后台任务播完即退出，不留常驻服务。
#
# 用法: sh softboot.sh [aurora|abyss|minimal|nebula]
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
get() { grep -E '^PRESET=' "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$1
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=$(get); case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac ;; esac
ZIP="$MOD/presets/bootanimation-$P.zip"
[ -f "$ZIP" ] || { echo "预设缺失：$ZIP"; exit 1; }

echo "[AuroraSoftBoot] 预设=$P"
setprop debug.bootanimation.path "$ZIP" 2>/dev/null
# 后台等框架回来（最多 90s），播完即退出
( i=0
  while [ "$i" -lt 45 ]; do
    sleep 2
    [ "$(getprop init.svc.zygote 2>/dev/null)" = "running" ] && [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    i=$((i+1))
  done
  sleep 2
  setprop debug.bootanimation.path "$ZIP" 2>/dev/null
  setprop ctl.start bootanim 2>/dev/null
  sleep 12
  setprop service.bootanim.exit 1 2>/dev/null
) >/dev/null 2>&1 &
setprop ctl.restart zygote 2>/dev/null
echo "[AuroraSoftBoot] 已触发软重启，框架回来后自动播放一次 $P"
