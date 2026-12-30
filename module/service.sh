#!/system/bin/sh
# 极光开机动画 · 开机后一次性收尾 + 低频保险看门 + 可选软重启守护
# （KernelSU late_start service / Magisk late_start service 通用）
#
# v2.0.0 修 v1.9 的真实漏洞：默认 SOFTBOOT_GUARD=0 时脚本直接 exit 0，
# 宣称的「持续看门」根本没运行。现在无论守护开关如何，都保留一个
# 30s 一次、只 getprop / setprop 的极低频看门（不采样、不播动画、不写文件）：
#   发现 service.bootanim.exit=0 或 debug.sf.nobootanimation 被改回 0/空，
#   且 bootanim 没在跑，就立刻复位。这是 ROM 属性触发器把标志改回去时
#   防「亮屏/解锁又播一遍」的最后一道常驻保险。
#
# 真正让开机动画生效的是 post-fs-data.sh 的早期 bind；本脚本负责收干净。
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

# ---- 阶段一：等开机完成，做一次统一收尾（不依赖 KernelSU 专有钩子） ----
i=0
while [ "$i" -lt 40 ]; do
  [ "$(bootval)" = "1" ] && break
  sleep 3
  i=$((i+1))
done
sh "$REL" >/dev/null 2>&1
echo "service released bind $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null

G=$(getconf SOFTBOOT_GUARD)
case "$G" in 1|2) ;; *) G=0 ;; esac
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac
LIMIT=0
[ "$G" = "2" ] && LIMIT=200
was_booted=1
last_down=''
cooldown=0
tick=0

# ---- 阶段二：常驻低频看门（默认也运行） ----
# 守护开关只控制「是否自动播放」，不影响看门；这是 v2.0.0 的关键修正。
while :; do
  sleep 3
  tick=$((tick+1))
  [ "$cooldown" -gt 0 ] && cooldown=$((cooldown-1))
  cur_boot=$(bootval)

  # (a) 保险看门：v2.1.0 加 sys.boot_completed=1 门控。
  #     若 late_start service 在 bootanim 播放前就跑起来，不看门控地置
  #     nobootanimation=1 会把本次开机动画直接掐掉（「重启没效果」的成因之一）。
  #     只在开机完成、且 bootanim 没运行时复位标志，也不打断主动预览。
  if [ "$cur_boot" = "1" ]; then
    svc=$(getprop init.svc.bootanim 2>/dev/null)
    case "$svc" in running|stopping|restarting) ;; *)
      [ "$(getprop service.bootanim.exit 2>/dev/null)" = "0" ] && setprop service.bootanim.exit 1 2>/dev/null
      nb=$(getprop debug.sf.nobootanimation 2>/dev/null)
      [ "$nb" != "1" ] && setprop debug.sf.nobootanimation 1 2>/dev/null
      ;;
    esac
  fi

  # (b) 可选自动播放：只认 sys.boot_completed 完整 1→0→1 周期
  #     亮屏/解锁时该值恒为 1，绝不触发；无 zygote/pid 抖动判定分支。
  [ "$cur_boot" != "1" ] && last_down=1
  hit=0
  [ "$G" != "0" ] && [ "$was_booted" = "1" ] && [ -n "$last_down" ] && [ "$cur_boot" = "1" ] && hit=1

  if [ "$hit" = "1" ] && [ "$cooldown" = "0" ]; then
    sleep 3
    if [ "$(bootval)" = "1" ] && [ "$(getprop init.svc.zygote 2>/dev/null)" = "running" ]; then
      sh "$MOD/bin/preview.sh" "$P" 6 >/dev/null 2>&1
      sh "$REL" >/dev/null 2>&1
      echo "softboot confirmed preset=$P $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
    fi
    cooldown=10
    last_down=''
    was_booted=1
  fi

  if [ $((tick % 20)) -eq 0 ]; then
    echo "alive guard=$G preset=$P boot=$cur_boot watchdog=on $(date '+%m-%d %H:%M:%S')" > "$CFG/guard.state" 2>/dev/null
  fi
  [ "$LIMIT" -gt 0 ] && [ "$tick" -ge "$LIMIT" ] && {
    echo "限时守护结束 guard=2 $(date '+%m-%d %H:%M')" > "$CFG/guard.state" 2>/dev/null
    exit 0
  }
done
