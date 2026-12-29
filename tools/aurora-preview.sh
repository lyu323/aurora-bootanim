#!/system/bin/sh
# 极光开机动画 · 临时 root / 软重启即时预览脚本
#
# 目的：不刷模块、不改系统分区、不需要「完整重启」，只要一次性的临时 root
#       （KernelSU 临时授权 / 越狱模式 / adb shell su / Magisk 单次授权）就能播放动画。
#
# 原理（AOSP 标准调试通道）：
#   setprop debug.bootanimation.path <zip>   # 让 bootanimation 进程读指定包
#   setprop ctl.start bootanim               # 手动拉起 bootanim 服务
#   setprop service.bootanim.exit 1          # 停止
# 软重启（ctl.restart zygote）不会重新走开机流程，因此用上面这条通道在软重启后
# 依然能看到动画；不需要刷 splash、不需要硬重启、不需要 systemless 挂载。
#
# 安全边界：只写 /data/local 下一个临时 zip 与三个调试属性；
#   不 setenforce、不 resetprop 伪装、不 remount、不刷 boot/vendor、不联网、不装二进制。
#
# 用法：
#   sh aurora-preview.sh aurora              # 用模块自带预设（需已刷模块）
#   sh aurora-preview.sh abyss 5
#   sh aurora-preview.sh /sdcard/Download/bootanimation-aurora.zip 5
#   sh aurora-preview.sh --softreboot aurora 5   # 播放后顺带软重启 zygote
#   sh aurora-preview.sh --stop                 # 停止并清掉调试属性
#   sh aurora-preview.sh --status              # 查看当前调试属性

set +e
MOD=/data/adb/modules/aurora_bootanim
TMP=/data/local/aurora_bootanim_preview.zip

log() { echo "[AuroraPreview] $*"; }

verify_zip() {
  z="$1"
  [ -f "$z" ] || { log "找不到：$z"; return 1; }
  # desc.txt 首行必须是「宽 高 帧率」
  unzip -p "$z" desc.txt 2>/dev/null | head -n 1 | grep -Eq '^[0-9]+ [0-9]+ [0-9]+$' || {
    log "desc.txt 不合法，不是标准 bootanimation.zip：$z"; return 1; }
  log "已校验 $z ($(wc -c < "$z") bytes)"
  return 0
}

stop() {
  setprop service.bootanim.exit 1 2>/dev/null
  setprop debug.bootanimation.path '' 2>/dev/null
  log "已停止动画并清空调试属性"
}

status() {
  echo "AuroraPreview status"
  echo "  debug.bootanimation.path = $(getprop debug.bootanimation.path 2>/dev/null)"
  echo "  service.bootanim.exit    = $(getprop service.bootanim.exit 2>/dev/null)"
  echo "  init.svc.bootanim        = $(getprop init.svc.bootanim 2>/dev/null)"
  [ -f "$TMP" ] && echo "  temp zip = $(wc -c < "$TMP") bytes" || echo "  temp zip = 无"
  if [ -d "$MOD/presets" ]; then
    echo "  模块预设：$(ls "$MOD/presets" 2>/dev/null | tr '\n' ' ')"
  else
    echo "  模块预设：未刷模块（可直接传 zip 路径）"
  fi
}

SOFT=0
case "$1" in
  --stop) stop; exit 0 ;;
  --status) status; exit 0 ;;
  --softreboot) SOFT=1; shift ;;
esac

NAME=${1:-aurora}
SECS=${2:-5}
case "$SECS" in ''|*[!0-9]*) SECS=5 ;; esac
[ "$SECS" -lt 1 ] && SECS=1
[ "$SECS" -gt 30 ] && SECS=30

case "$NAME" in
  aurora|abyss|minimal|nebula) SRC="$MOD/presets/bootanimation-$NAME.zip" ;;
  *) SRC="$NAME" ;;
esac

verify_zip "$SRC" || {
  log "提示：把交付包里的 bootanimation-*.zip 放到 /sdcard/Download/ 后传完整路径，";
  log "      或先刷入模块使用自带预设。"; exit 1; }

# 只在 /data/local 下放一份临时副本，bootanimation 进程（graphics 用户）可读
cp -f "$SRC" "$TMP" 2>/dev/null || { log "复制到 /data/local 失败（需要临时 root）"; exit 1; }
chmod 0644 "$TMP" 2>/dev/null

stop >/dev/null 2>&1
setprop debug.bootanimation.path "$TMP" 2>/dev/null
setprop ctl.start bootanim 2>/dev/null
log "已触发播放：$(getprop debug.bootanimation.path 2>/dev/null)（${SECS}s）"
log "软重启模式下不会走开机流程，本通道同样有效。"

sleep "$SECS"
stop

if [ "$SOFT" = "1" ]; then
  log "执行软重启 zygote（不重启内核，模块与动画配置保持）"
  setprop ctl.restart zygote 2>/dev/null
fi
exit 0
