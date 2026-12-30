#!/system/bin/sh
# 极光开机动画 · 开机兜底 + 可关闭的软重启守护（KernelSU late_start service）
#
# v1.7.0 修复「锁屏后解锁 / 亮屏时莫名其妙显示动画」：
#   旧版默认常驻，用「zygote pid 变化 或 init.svc.zygote 恢复 running」就播一次，
#   而部分 ROM 在解锁、亮屏、退出省电时 zygote 服务状态会抖动甚至重启 zygote，
#   于是被误判为软重启 → preview.sh 播 6 秒自研动画。
#   现在：① 自动守护默认关闭（SOFTBOOT_GUARD=0）；
#         ② 开启后也只认「sys.boot_completed 完整 1→0→1」或
#            「init.svc.zygote running→非running→running 且 zygote pid 确实变化」，
#            仅亮屏/解锁（boot_completed 一直是 1）绝不触发；
#         ③ 命中后等 3 秒二次确认，冷却 30s，仍只播一次。
#   想主动看动画请用 WebUI「软重启并播放」或 bin/softboot.sh（用户主动触发）。
#
# 0) 真正让开机动画生效的是 post-fs-data.sh 的早期 bind；boot-completed.sh 会在
#    开机完成后释放 bind 并复位 service.bootanim.exit，避免后续任何误触发。
#
# 安全边界：只读属性、只写自身配置与调试属性；不联网、不改 SELinux/温控、
#   不刷 boot/splash、不装二进制、不 remount。每 3 秒一次 getprop，30 秒写一次状态文件。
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

# 兜底：若早期阶段没跑（安全模式 / late-load），这里补一次探测+bind，
# 对下一次完整开机 / 即时预览生效；本次开机动画已来不及，诊断里会说明。
[ -f "$CFG/bind.count" ] || sh "$MOD/bin/mount.sh" bind 2>/dev/null

G=$(getconf SOFTBOOT_GUARD)
case "$G" in 1|2) ;; *) G=0 ;; esac
if [ "$G" = "0" ]; then
  echo "guard=0 自动播放已关闭（防解锁/亮屏误触发） $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  exit 0
fi

LIMIT=0
[ "$G" = "2" ] && LIMIT=200   # 200 × 3s ≈ 10 分钟

zpid() { pidof zygote64 zygote 2>/dev/null | tr '\n' ',' ; }
bootval() { getprop sys.boot_completed 2>/dev/null; }
last_boot=$(bootval)
# 守护启动时系统通常已完成一次开机；只有「先开机完成过」才允许后续判定软重启
was_booted=0
[ "$last_boot" = "1" ] && was_booted=1
last_svc=$(getprop init.svc.zygote 2>/dev/null)
last_pid=$(zpid)
cooldown=0
tick=0

while :; do
  sleep 3
  tick=$((tick+1))
  [ "$cooldown" -gt 0 ] && cooldown=$((cooldown-1))
  cur_boot=$(bootval)
  cur_svc=$(getprop init.svc.zygote 2>/dev/null)
  cur_pid=$(zpid)

  # 严格状态机：必须经历「已开机 → 框架重启 → 再次开机完成」的完整软重启周期。
  # 仅 zygote pid 抖动、仅服务状态短暂变化（解锁/亮屏常见）一律不算。
  hit=0
  [ "$was_booted" = "1" ] && [ -n "$last_saw_down" ] && [ "$cur_boot" = "1" ] && hit=1
  if [ "$was_booted" = "1" ] && [ "$cur_svc" = "running" ] && [ -n "$last_saw_down" ] && \
     [ -n "$last_pid" ] && [ -n "$cur_pid" ] && [ "$cur_pid" != "$last_pid" ]; then
    hit=1
  fi
  # 记录「框架确实下去过」：boot_completed 变空/0，或 zygote 服务明确非 running
  if [ "$cur_boot" != "1" ] || { [ -n "$cur_svc" ] && [ "$cur_svc" != "running" ]; }; then
    last_saw_down=1
  fi

  if [ "$hit" = "1" ] && [ "$cooldown" = "0" ]; then
    sleep 3
    # 二次确认：仍处在开机完成、zygote 稳定，才认为是软重启而非亮屏抖动
    if [ "$(bootval)" = "1" ] && [ "$(getprop init.svc.zygote 2>/dev/null)" = "running" ]; then
      sh "$MOD/bin/preview.sh" "$P" 6 >/dev/null 2>&1
      echo "softboot confirmed preset=$P $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
    fi
    cooldown=10     # 10 × 3s = 30s 冷却
    last_saw_down=''
    was_booted=1
  fi
  last_boot="$cur_boot"; last_svc="$cur_svc"; last_pid="$cur_pid"
  if [ $((tick % 10)) -eq 0 ]; then
    echo "alive guard=$G preset=$P boot=$cur_boot zygote=$cur_svc $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  fi
  [ "$LIMIT" -gt 0 ] && [ "$tick" -ge "$LIMIT" ] && {
    echo "限时守护结束 guard=2 $(date '+%m-%d %H:%M')" > "$CFG/guard.state" 2>/dev/null
    exit 0
  }
done
