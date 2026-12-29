#!/system/bin/sh
# 极光开机动画 · 开机完成钩子（KernelSU 官方标准模块文件）
#
# 在 sys.boot_completed=1 之后由管理器执行一次：把调试属性重新对齐到当前预设，
# 并把「本次开机」的关键状态写进 $CFG/boot.state，供 WebUI「一键诊断」读取。
# 与 service.sh 的开机兜底互补：即使 service.sh 未启动，开机完成后也会补一次。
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
ZIP="$MOD/presets/bootanimation-$P.zip"
[ -f "$ZIP" ] || exit 0

setprop debug.bootanimation.path "$ZIP" 2>/dev/null
{
  echo "boot_completed=$(getprop sys.boot_completed)"
  echo "preset=$P"
  echo "debug_path=$(getprop debug.bootanimation.path)"
  echo "systemless=$([ -f "$MOD/system/media/bootanimation.zip" ] && wc -c < "$MOD/system/media/bootanimation.zip" || echo 缺失)"
  echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
  echo "time=$(date '+%m-%d %H:%M:%S')"
} > "$CFG/boot.state" 2>/dev/null
