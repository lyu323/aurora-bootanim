#!/system/bin/sh
# 极光开机动画 · 开机完成钩子（KernelSU 官方标准模块文件）
#
# v1.7.0 修复「锁屏后解锁 / 亮屏时莫名其妙显示动画」的关键一步：
#   bootanim 只在开机早期读一次 zip，但部分 ROM 在亮屏、解锁、SurfaceFlinger
#   重启时会再次拉起 bootanim。开机完成后若早期 bind 仍挂着，就会把自研动画
#   又播一遍；若 service.bootanim.exit 残留 0，甚至会一直循环不退出。
#   所以这里在 sys.boot_completed=1 后：
#     ① 解除 post-fs-data 的 bind，让动画路径恢复原厂文件；
#     ② 把 service.bootanim.exit 复位为 1（AOSP 的退出标志）；
#     ③ 记录 released 状态到 boot.state 供诊断查看。
#   下次完整开机 post-fs-data.sh 会重新 bind，开机动画照常生效，完全可逆。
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
# ① 释放开机早期的 bind（可逆，下次完整开机自动重挂）
sh "$MOD/bin/mount.sh" unbind >/dev/null 2>&1
# ② 复位退出标志，避免后续误拉起的 bootanim 一直循环
setprop service.bootanim.exit 1 2>/dev/null
RELEASED=$(date '+%m-%d %H:%M:%S')

{
  echo "boot_completed=$(getprop sys.boot_completed)"
  echo "preset=$P"
  echo "early_state=$([ -f "$CFG/early.state" ] && cat "$CFG/early.state" || echo 未执行)"
  echo "detected_paths=$([ -f "$CFG/paths.state" ] && tr '\n' ' ' < "$CFG/paths.state" || echo 无)"
  echo "bound_at_boot=$BOUND_BEFORE"
  echo "bind_released_at=$RELEASED（开机后已释放，防亮屏/解锁误显示）"
  echo "exit_flag_reset=1"
  echo "systemless=$([ -f "$MOD/system/media/bootanimation.zip" ] && wc -c < "$MOD/system/media/bootanimation.zip" || echo 缺失)"
  echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
  echo "time=$RELEASED"
} > "$CFG/boot.state" 2>/dev/null
