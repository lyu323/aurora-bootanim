#!/system/bin/sh
# 极光开机动画 · 开机完成钩子（KernelSU 官方标准模块文件）
#
# v1.9.0：这只是「更早触发」的加速通道， Magisk/APatch 没有此钩子，
# 真正的收尾由 service.sh 独立完成（见 bin/release.sh）。两者都调同一
# 幂等脚本，谁先跑都一样。
#
# 在 sys.boot_completed=1 之后由管理器执行一次：拆掉 post-fs-data 的早期 bind、
# 复位 service.bootanim.exit=1，让亮屏/解锁/SurfaceFlinger 重启时系统若误拉起
# bootanim 也立刻退出且读到原厂动画。下次完整开机由 post-fs-data 重新 bind。
#
# 非常驻、不循环、不联网、不写系统分区、不改 SELinux/温控。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
mkdir -p "$CFG" 2>/dev/null

getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac

BOUND_BEFORE=$(cat "$CFG/bind.count" 2>/dev/null || echo 0)
sh "$MOD/bin/release.sh" >/dev/null 2>&1
RELEASED=$(date '+%m-%d %H:%M:%S')

{
  echo "boot_completed=$(getprop sys.boot_completed)"
  echo "preset=$P"
  echo "early_state=$([ -f "$CFG/early.state" ] && cat "$CFG/early.state" || echo 未执行)"
  echo "detected_paths=$([ -f "$CFG/paths.state" ] && tr '\n' ' ' < "$CFG/paths.state" || echo 无)"
  echo "bound_at_boot=$BOUND_BEFORE"
  echo "bind_released_at=$RELEASED（开机后已释放，防亮屏/解锁误显示）"
  echo "release_backend=bin/release.sh（service.sh 同款，跨 KSU/Magisk 通用）"
  echo "exit_flag_reset=1"
  echo "systemless=$([ -f "$MOD/system/media/bootanimation.zip" ] && wc -c < "$MOD/system/media/bootanimation.zip" || echo 缺失)"
  echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
  echo "time=$RELEASED"
} > "$CFG/boot.state" 2>/dev/null
