#!/system/bin/sh
# 极光开机动画 · 开机阶段兜底 + 软重启守护（KernelSU late_start service）
#
# 为什么需要它：
#  1) KSU 3.x 的 system/ 挂载依赖 metamodule；没装 metamodule 或 /system/media 是软链时，
#     systemless 覆盖不生效，开机仍是原厂动画。KSU 官方明确「模块脚本无需 metamodule 即可工作」，
#     所以这里改用 AOSP 调试属性 debug.bootanimation.path 指向模块内预设 zip，开机即生效。
#  2) 软重启（ctl.restart zygote）不重走开机流程，bootanim 服务不会被自动拉起；
#     守护用「双信号」判定：zygote pid 变化 或 init.svc.zygote 从非 running 恢复为 running，
#     命中后手动 setprop ctl.start bootanim 播放一次自研动画（带 25s 冷却，避免重复播）。
#
# 开关：/data/adb/aurora_bootanim/bootanim.conf 的 SOFTBOOT_GUARD=
#   1 常驻守护（默认） / 2 限时守护（开机后 10 分钟内，省电） / 0 只设开机兜底属性后退出
# 心跳状态写入 $CFG/guard.state，WebUI 的「一键诊断」会读它，便于确认守护是否活着。
#
# 安全边界：只读属性、只写三个调试属性与自身配置；不联网、不改 SELinux/温控、
#   不刷 boot/splash、不装二进制、不 remount。每 3 秒一次 getprop，30 秒才写一次状态文件。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
mkdir -p "$CFG" 2>/dev/null

getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac
ZIP="$MOD/presets/bootanimation-$P.zip"
[ -f "$ZIP" ] || exit 0

# 开机兜底：即使 systemless 没挂上，BootAnimation 也从这里读自定义包
setprop debug.bootanimation.path "$ZIP" 2>/dev/null

G=$(getconf SOFTBOOT_GUARD)
case "$G" in 1|2) ;; *) G=1 ;; esac
[ "$(getconf SOFTBOOT_GUARD)" = "0" ] && { echo "guard=0 已禁用守护 $(date '+%m-%d %H:%M')" > "$CFG/guard.state" 2>/dev/null; exit 0; }

LIMIT=0
[ "$G" = "2" ] && LIMIT=200   # 200 × 3s ≈ 10 分钟

zpid() { pidof zygote64 zygote 2>/dev/null | tr '\n' ',' ; }
last_svc=$(getprop init.svc.zygote 2>/dev/null)
last_pid=$(zpid)
cooldown=0
tick=0

while :; do
  sleep 3
  tick=$((tick+1))
  [ "$cooldown" -gt 0 ] && cooldown=$((cooldown-1))
  cur_svc=$(getprop init.svc.zygote 2>/dev/null)
  cur_pid=$(zpid)
  hit=0
  [ -n "$last_pid" ] && [ -n "$cur_pid" ] && [ "$cur_pid" != "$last_pid" ] && hit=1
  [ "$cur_svc" = "running" ] && [ -n "$last_svc" ] && [ "$last_svc" != "running" ] && hit=1
  if [ "$hit" = "1" ] && [ "$cooldown" = "0" ]; then
    sleep 2
    setprop debug.bootanimation.path "$ZIP" 2>/dev/null
    setprop ctl.start bootanim 2>/dev/null
    cooldown=9
    echo "softboot played preset=$P $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  fi
  last_svc="$cur_svc"; last_pid="$cur_pid"
  # 每 30s 写一次心跳（10 个 tick × 3s），低频落盘
  if [ $((tick % 10)) -eq 0 ]; then
    echo "alive guard=$G preset=$P zygote=$cur_svc zygote_pid=$cur_pid $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  fi
  [ "$LIMIT" -gt 0 ] && [ "$tick" -ge "$LIMIT" ] && {
    echo "限时守护结束 guard=2 $(date '+%m-%d %H:%M')" > "$CFG/guard.state" 2>/dev/null
    exit 0
  }
done
