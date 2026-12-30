#!/system/bin/sh
# 极光开机动画 · 独立临时 root / 软重启即时预览（未刷模块也能用）
#
# v2.0.0：不再依赖 AOSP 不存在的 debug.bootanimation.path。
#  AOSP bootanimation 按固定顺序读 /apex > /product > /oem > /system 下第一个存在的
#  bootanimation.zip；且 service.bootanim.exit=1 会让手动拉起的动画立刻退出。
#  正确顺序（AOSP FORMAT.md）：bind 到真实路径 → service.bootanim.exit 0 → ctl.start bootanim
#  → 播完 umount 一层并置 exit 1。
#
# 安全边界：只写 /data/local 下一个临时 zip、bind 到已存在的动画文件、三个调试属性；
#   不 setenforce、不 resetprop 伪装、不 remount rw、不刷 boot/vendor、不联网、不装二进制。
#
# 用法：
#   sh aurora-preview.sh /sdcard/Download/bootanimation-aurora.zip 5
#   sh aurora-preview.sh --softreboot aurora 5   # 播放后顺带软重启 zygote
#   sh aurora-preview.sh --stop                 # 停止并解除 bind
#   sh aurora-preview.sh --status               # 查看状态
set +e
TMP=/data/local/aurora_bootanim_preview.zip
BOUND=/data/local/aurora_bootanim_preview.bound
CFG=/data/adb/aurora_bootanim
LOCK=/data/local/aurora_bootanim_preview.lock

log() { echo "[AuroraPreview] $*"; }

verify_zip() {
  z="$1"
  [ -f "$z" ] || { log "找不到：$z"; return 1; }
  unzip -p "$z" desc.txt 2>/dev/null | head -n 1 | grep -Eq '^[0-9]+ [0-9]+ [0-9]+$' || {
    log "desc.txt 不合法，不是标准 bootanimation.zip：$z"; return 1; }
  log "已校验 $z ($(wc -c < "$z") bytes)"
  return 0
}

# 探测这台机器真实存在的动画路径；优先复用模块已探测结果
probe() {
  if [ -f "$CFG/paths.state" ]; then
    cat "$CFG/paths.state"
    return
  fi
  BB=/data/adb/ksu/bin/busybox
  [ -x "$BB" ] || BB=''
  {
    ${BB:+$BB }strings /system/bin/bootanimation 2>/dev/null | grep -E '^/[a-zA-Z0-9_./-]*bootanimation[^ ]*\.zip$'
    for f in /apex/com.android.bootanimation/etc/bootanimation.zip \
             /product/media/bootanimation-dark.zip /product/media/bootanimation.zip \
             /oem/media/bootanimation.zip /system/media/bootanimation-encrypted.zip \
             /system/media/bootanimation.zip /my_product/media/bootanimation.zip \
             /vendor/media/bootanimation.zip /cust/media/bootanimation.zip; do echo "$f"; done
  } 2>/dev/null | sort -u | while read -r f; do [ -f "$f" ] && echo "$f"; done
}

unbind_tmp() {
  [ -f "$BOUND" ] || return 0
  while read -r f; do [ -n "$f" ] || continue; umount "$f" 2>/dev/null; done < "$BOUND"
  : > "$BOUND" 2>/dev/null
}

stop() {
  trap - 0 INT TERM 2>/dev/null
  setprop service.bootanim.exit 1 2>/dev/null
  setprop debug.sf.nobootanimation 1 2>/dev/null
  unbind_tmp
  rmdir "$LOCK" 2>/dev/null
  log "已停止动画并解除预览 bind，退出标志已复位"
}

status() {
  echo "AuroraPreview status"
  echo "  service.bootanim.exit = $(getprop service.bootanim.exit 2>/dev/null)"
  echo "  init.svc.bootanim     = $(getprop init.svc.bootanim 2>/dev/null)"
  echo "  真实动画路径          = $(probe | tr '\n' ' ')"
  echo "  预览 bind 路径        = $([ -f "$BOUND" ] && tr '\n' ' ' < "$BOUND" || echo 无)"
  [ -f "$TMP" ] && echo "  temp zip = $(wc -c < "$TMP") bytes" || echo "  temp zip = 无"
}

SOFT=0
case "$1" in
  --stop) stop; exit 0 ;;
  --status) status; exit 0 ;;
  --softreboot) SOFT=1; shift ;;
esac

NAME=${1:-/sdcard/Download/bootanimation-aurora.zip}
SECS=${2:-5}
case "$SECS" in ''|*[!0-9]*) SECS=5 ;; esac
[ "$SECS" -lt 1 ] && SECS=1
[ "$SECS" -gt 30 ] && SECS=30

case "$NAME" in
  aurora|abyss|minimal|nebula) SRC="/sdcard/Download/bootanimation-$NAME.zip" ;;
  *) SRC="$NAME" ;;
esac
verify_zip "$SRC" || { log "请把 bootanimation-*.zip 放到 /sdcard/Download/ 后传完整路径"; exit 1; }
mkdir "$LOCK" 2>/dev/null || { log "已有预览在进行，跳过本次（防叠加 bind）"; exit 0; }
trap 'stop' 0
trap 'stop; exit 130' INT
trap 'stop; exit 143' TERM
cp -f "$SRC" "$TMP" 2>/dev/null || { log "复制到 /data/local 失败（需要临时 root）"; rmdir "$LOCK"; exit 1; }
chmod 0644 "$TMP" 2>/dev/null

unbind_tmp
: > "$BOUND" 2>/dev/null
probe | while read -r f; do
  [ -f "$f" ] || continue
  if mount -o bind "$TMP" "$f" 2>/dev/null; then
    echo "$f" >> "$BOUND"
    log "bind: $f"
  fi
done

# AOSP 官方调试顺序：先清退出标志，再拉起服务
setprop service.bootanim.exit 0 2>/dev/null
setprop debug.sf.nobootanimation 0 2>/dev/null
setprop ctl.start bootanim 2>/dev/null
log "已触发播放（${SECS}s）：bind 到 $(wc -l < "$BOUND" 2>/dev/null) 个真实路径"

sleep "$SECS"
stop

if [ "$SOFT" = "1" ]; then
  log "执行软重启 zygote（不重启内核，动画配置保持）"
  setprop ctl.restart zygote 2>/dev/null
fi
exit 0
