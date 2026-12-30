#!/system/bin/sh
# 极光开机动画 · 开机后一次性收尾 + 可关闭的软重启守护
# （KernelSU late_start service / Magisk late_start service 通用）
#
# v1.9.0 彻底修「锁屏后解锁 / 亮屏时莫名其妙显示动画」：
#   ① 不再把收尾只交给 KernelSU 专有的 boot-completed.sh。本脚本在 late_start
#      service 里自己等 sys.boot_completed=1，然后调 bin/release.sh 拆掉全部 bind
#      并复位 service.bootanim.exit —— KSU / Magisk / APatch 都覆盖。
#   ② 删除了 v1.7 守护里「init.svc.zygote 恢复 running 且 pid 变化」这条判定：
#      部分 ROM 在解锁、亮屏、退出省电时会重启 zygote 组件，pid 确实会变，
#      于是被当成软重启播一次动画。现在只认 sys.boot_completed 完整 1→0→1 周期。
#   ③ 守护期间持续看门：发现 service.bootanim.exit 异常为 0 且 bootanim 没在
#      运行，立刻复位 1，避免 preview.sh 被杀后的残留让后续亮屏拉起循环动画。
#   ④ 删掉「开机后兜底补挂 bind」：开机完成后再挂覆盖正是误显示的来源。
#
# 真正让开机动画生效的是 post-fs-data.sh 的早期 bind；本脚本负责把它收干净。
# 0=关闭自动播放（默认，推荐）/ 1=常驻守护 / 2=限时 10 分钟。
# 想主动看动画请用 WebUI「软重启并播放」或 bin/softboot.sh（用户主动触发）。
#
# 安全边界：只读属性、只写自身配置与调试属性；不联网、不改 SELinux/温控、
#   不刷 boot/splash、不装二进制、不 remount。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
mkdir -p "$CFG" 2>/dev/null
REL=$MOD/bin/release.sh

getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
bootval() { getprop sys.boot_completed 2>/dev/null; }

# ---- 阶段一：等开机完成，做一次统一收尾（不依赖 boot-completed.sh） ----
# late_start service 与开机并行，最多等 ~120s；KSU 的 boot-completed.sh 可能先跑，
# release.sh 幂等，重复调用无副作用。
i=0
while [ "$i" -lt 40 ]; do
  [ "$(bootval)" = "1" ] && break
  sleep 3
  i=$((i+1))
done
if [ "$i" -lt 40 ]; then
  sh "$REL" >/dev/null 2>&1
  echo "service released bind $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
else
  # 超时（异常 ROM）也强制收尾，宁可不开机动画也不能让覆盖一直挂着
  sh "$REL" >/dev/null 2>&1
  echo "service release after timeout $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
fi

# ---- 阶段二：可选软重启守护 ----
G=$(getconf SOFTBOOT_GUARD)
case "$G" in 1|2) ;; *) G=0 ;; esac
if [ "$G" = "0" ]; then
  echo "guard=0 自动播放已关闭；bind 已释放（防解锁/亮屏误触发） $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  exit 0
fi

P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac
LIMIT=0
[ "$G" = "2" ] && LIMIT=200   # 200 × 3s ≈ 10 分钟
was_booted=1
last_down=''
cooldown=0
tick=0

while :; do
  sleep 3
  tick=$((tick+1))
  [ "$cooldown" -gt 0 ] && cooldown=$((cooldown-1))
  cur_boot=$(bootval)

  # 只看「开机完成 → 框架重启 → 再次开机完成」完整周期；亮屏/解锁时
  # sys.boot_completed 恒为 1，绝不触发。
  [ "$cur_boot" != "1" ] && last_down=1
  hit=0
  [ "$was_booted" = "1" ] && [ -n "$last_down" ] && [ "$cur_boot" = "1" ] && hit=1

  if [ "$hit" = "1" ] && [ "$cooldown" = "0" ]; then
    sleep 3
    if [ "$(bootval)" = "1" ] && [ "$(getprop init.svc.zygote 2>/dev/null)" = "running" ]; then
      sh "$MOD/bin/preview.sh" "$P" 6 >/dev/null 2>&1
      sh "$REL" >/dev/null 2>&1
      echo "softboot confirmed preset=$P $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
    fi
    cooldown=10     # 30s 冷却
    last_down=''
    was_booted=1
  fi

  # 持续看门：exit 标志被任何东西改成 0 且 bootanim 没在跑，就立刻复位。
  # 这是 preview.sh 异常被杀 / ROM 属性触发器留下 0 时的最后一道保险。
  if [ "$(getprop service.bootanim.exit 2>/dev/null)" = "0" ]; then
    svc=$(getprop init.svc.bootanim 2>/dev/null)
    case "$svc" in running|stopping|restarting) ;; *) setprop service.bootanim.exit 1 2>/dev/null ;; esac
  fi

  if [ $((tick % 10)) -eq 0 ]; then
    echo "alive guard=$G preset=$P boot=$cur_boot $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  fi
  [ "$LIMIT" -gt 0 ] && [ "$tick" -ge "$LIMIT" ] && {
    echo "限时守护结束 guard=2 $(date '+%m-%d %H:%M')" > "$CFG/guard.state" 2>/dev/null
    exit 0
  }
done
