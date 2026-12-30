#!/system/bin/sh
# 极光开机动画 · 临时 root / 软重启即时预览
#
# v2.0.0：release.sh 开机后会置 debug.sf.nobootanimation=1（AOSP 官方禁播开关），
#   主动预览必须临时放开为 0，否则 ctl.start bootanim 直接退出；播完 stop() 置回 1。
#
# v1.9.0：加 trap 兜底。旧版若脚本在 sleep 期间被杀（强制停止 / 进程回收），
#   service.bootanim.exit=0 与一层 bind 会残留 —— 之后任何一次亮屏/解锁
#   拉起 bootanim 都会循环播放不退出，即「莫名其妙显示动画」的另一真因。
#   现在 EXIT/INT/TERM 一律走 stop()，且 stop() 调统一 release.sh 拆全部层。
#
# v1.5.0 修正（之前预览"没效果"的真因）：
#  AOSP bootanimation 没有 debug.bootanimation.path 属性，且开机完成后
#  service.bootanim.exit=1 —— 手动 ctl.start bootanim 会被 checkExit() 立刻结束。
#  官方 AOSP FORMAT.md 给的调试顺序是：service.bootanim.exit=0 → ctl.start bootanim。
#
# 现在走与开机同一条可靠通道：把临时 zip 用 mount -o bind 叠到探测出的真实路径上，
# 再清退出标志拉起 bootanim；播完 umount 一层并置 exit=1。systemless、不写分区。
#
# 安全边界：只写 /data/local 下一个临时 zip、bind 到已存在的动画文件、三个调试属性；
#   不 setenforce、不 resetprop 伪装、不 remount rw、不刷 boot/vendor、不联网、不装二进制。
#
# 用法：
#   sh preview.sh aurora 5            # 用模块自带预设
#   sh preview.sh /sdcard/Download/bootanimation-aurora.zip 5
#   sh preview.sh --softreboot aurora 5   # 播放后顺带软重启 zygote
#   sh preview.sh --stop              # 停止并解除 bind
#   sh preview.sh --status            # 查看状态
set +e
MOD=${0%/bin/preview.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
TMP=/data/local/aurora_bootanim_preview.zip
PBOUND=$CFG/preview.bound
LOCK=$CFG/preview.lock

log() { echo "[AuroraPreview] $*"; }

verify_zip() {
  z="$1"
  [ -f "$z" ] || { log "找不到：$z"; return 1; }
  unzip -p "$z" desc.txt 2>/dev/null | head -n 1 | grep -Eq '^[0-9]+ [0-9]+ [0-9]+$' || {
    log "desc.txt 不合法，不是标准 bootanimation.zip：$z"; return 1; }
  log "已校验 $z ($(wc -c < "$z") bytes)"
  return 0
}

paths() {
  [ -f "$CFG/paths.state" ] || sh "$MOD/bin/mount.sh" probe >/dev/null 2>&1
  [ -f "$CFG/paths.state" ] || return 1
  cat "$CFG/paths.state"
}

bind_tmp() {
  : > "$PBOUND" 2>/dev/null
  paths | while read -r f; do
    [ -f "$f" ] || continue
    if mount -o bind "$TMP" "$f" 2>/dev/null; then
      echo "$f" >> "$PBOUND"
      log "bind: $f"
    fi
  done
}

unbind_tmp() {
  if [ -f "$PBOUND" ]; then
    while read -r f; do
      [ -n "$f" ] || continue
      umount "$f" 2>/dev/null
    done < "$PBOUND"
    : > "$PBOUND" 2>/dev/null
  fi
}

stop() {
  trap - 0 INT TERM 2>/dev/null
  # 先置退出标志让正在播的 bootanim 立刻 checkExit，再调统一收尾拆全部 bind 层
  setprop service.bootanim.exit 1 2>/dev/null
  unbind_tmp
  [ -f "$MOD/bin/release.sh" ] && sh "$MOD/bin/release.sh" >/dev/null 2>&1
  # 收尾会把 nobootanimation 置 1，这里再确认一次（无 release.sh 的独立场景）
  setprop debug.sf.nobootanimation 1 2>/dev/null
  rmdir "$LOCK" 2>/dev/null
  log "已停止动画并解除全部 bind，禁播开关已置回 1"
}

status() {
  echo "AuroraPreview status"
  echo "  service.bootanim.exit = $(getprop service.bootanim.exit 2>/dev/null)"
  echo "  debug.sf.nobootanimation = $(getprop debug.sf.nobootanimation 2>/dev/null)"
  echo "  init.svc.bootanim     = $(getprop init.svc.bootanim 2>/dev/null)"
  echo "  预览 bind 路径        = $([ -f "$PBOUND" ] && tr '\n' ' ' < "$PBOUND" || echo 无)"
  echo "  探测到的真实路径      = $([ -f "$CFG/paths.state" ] && tr '\n' ' ' < "$CFG/paths.state" || echo 未探测)"
  [ -f "$TMP" ] && echo "  temp zip = $(wc -c < "$TMP") bytes" || echo "  temp zip = 无"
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
  log "提示：把交付包里的 bootanimation-*.zip 放到 /sdcard/Download/ 后传完整路径，"
  log "      或先刷入模块使用自带预设。"; rmdir "$LOCK" 2>/dev/null; exit 1; }

mkdir -p "$CFG" 2>/dev/null
# 原子互斥锁：防止守护/手动/软重启并发进入，叠加 bind 后只 umount 一层导致动画残留
mkdir "$LOCK" 2>/dev/null || { log "已有预览在进行，跳过本次（防叠加 bind）"; exit 0; }
# 任何异常退出（被杀 / 中断 / 正常结束）都必须收尾，不能留 exit=0 或 bind 层
trap 'stop' 0
trap 'stop; exit 130' INT
trap 'stop; exit 143' TERM
cp -f "$SRC" "$TMP" 2>/dev/null || { log "复制到 /data/local 失败（需要临时 root）"; rmdir "$LOCK" 2>/dev/null; exit 1; }
chmod 0644 "$TMP" 2>/dev/null

# 清理上一次残留（不动 post-fs-data 的开机 bind）
unbind_tmp
bind_tmp

# AOSP 官方调试顺序：先清退出标志，再放开禁播开关，最后拉起服务
setprop service.bootanim.exit 0 2>/dev/null
setprop debug.sf.nobootanimation 0 2>/dev/null
setprop ctl.start bootanim 2>/dev/null
log "已触发播放（${SECS}s）：bind 到 $(wc -l < "$PBOUND" 2>/dev/null) 个真实路径"

sleep "$SECS"
stop   # 主动收尾；trap 0 里的二次调用因 stop 开头清了 trap 而不会重复

if [ "$SOFT" = "1" ]; then
  log "执行软重启 zygote（不重启内核，模块与动画配置保持）"
  setprop ctl.restart zygote 2>/dev/null
fi
exit 0
