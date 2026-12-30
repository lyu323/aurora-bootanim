#!/system/bin/sh
# 极光开机动画主控：只在模块目录内切换 systemless 覆盖文件，不直接写系统分区。
# 安全约束：预设白名单、路径固定、不联网、不装二进制、不改 SELinux/温控、不刷 boot/splash。
CFG=/data/adb/aurora_bootanim
MOD=/data/adb/modules/aurora_bootanim
BACKUP=$CFG/backup
LOG=$CFG/bootanim.log
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
DEST=$MOD/system/media/bootanimation.zip
mkdir -p "$CFG/backup" 2>/dev/null

log() { printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null; }
get() { grep -E "^PRESET=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }

valid() {
  case "$1" in aurora|abyss|minimal|nebula) return 0 ;; *) return 1 ;; esac
}

preset_zip() { echo "$MOD/presets/bootanimation-$1.zip"; }

# 校验一个 bootanimation.zip：desc.txt 合法、帧编号连续、全部为存储模式由构建期门禁保证
verify() {
  z=$1
  [ -f "$z" ] || { echo "missing: $z"; return 1; }
  unzip -p "$z" desc.txt 2>/dev/null | head -n 1 | grep -Eq '^[0-9]+ [0-9]+ [0-9]+$' || { echo "bad desc.txt"; return 1; }
  n=$(unzip -l "$z" 2>/dev/null | grep -cE 'part[0-9]+/[0-9]+\.png')
  [ "$n" -ge 2 ] || { echo "frames missing ($n)"; return 1; }
  echo "ok: $z ($(wc -c < "$z") bytes, $n frames)"
  return 0
}

apply() {
  P=$1
  [ -n "$P" ] || P=$(get)
  valid "$P" || { echo "未知预设：$P（仅 aurora / abyss / minimal）"; return 1; }
  src=$(preset_zip "$P")
  verify "$src" >/dev/null || { echo "预设包校验失败：$src"; return 1; }
  mkdir -p "$MOD/system/media" 2>/dev/null
  cp -f "$src" "$DEST" 2>/dev/null || { echo "复制失败，模块目录不可写"; return 1; }
  chmod 0644 "$DEST" 2>/dev/null
  grep -q '^PRESET=' "$CONF" 2>/dev/null && \
    sed -i "s/^PRESET=.*/PRESET=$P/" "$CONF" 2>/dev/null || echo "PRESET=$P" >> "$CONF" 2>/dev/null
  # v1.7.0：开机完成后 bind 已由 boot-completed.sh 释放，这里绝不重挂，
  # 否则亮屏/解锁被系统误拉起的 bootanim 会读到自研动画（「莫名其妙显示」）。
  # 下次完整开机由 post-fs-data.sh 用最新预设重新 bind。
  sh "$MOD/bin/mount.sh" unbind >/dev/null 2>&1
  log "apply $P (no remount, 防误触发)"
  echo "已切换到 $P ($(wc -c < "$DEST") bytes)"
  echo "下次完整开机由 post-fs-data 早期 bind 生效；当前不重挂，避免亮屏/解锁误显示。"
}

revert() {
  sh "$MOD/bin/mount.sh" unbind >/dev/null 2>&1
  if [ -f "$BACKUP/bootanimation.zip" ]; then
    cp -f "$BACKUP/bootanimation.zip" "$DEST" 2>/dev/null
    chmod 0644 "$DEST" 2>/dev/null
    echo "已还原安装前备份的原厂动画，重启生效"
  else
    rm -f "$DEST" 2>/dev/null
    echo "已移除模块覆盖文件；重启后由系统原动画接管（或直接在管理器卸载模块）"
  fi
  log "revert"
}

status() {
  echo "AuroraBootAnim status"
  echo "preset=$(get)"
  echo "mount_file=$([ -f "$DEST" ] && wc -c < "$DEST" || echo 缺失)"
  echo "system_file=$([ -f /system/media/bootanimation.zip ] && wc -c < /system/media/bootanimation.zip || echo 不存在)"
  echo "backup=$([ -f "$BACKUP/bootanimation.zip" ] && echo 已保存 || echo 无（系统本无动画）)"
  echo "presets:"
  for p in aurora abyss minimal nebula; do
    f=$(preset_zip "$p"); [ -f "$f" ] && echo "  $p $(wc -c < "$f") bytes" || echo "  $p 缺失"
  done
  echo "bind_state=$(cat "$CFG/bind.count" 2>/dev/null || echo 0) 个路径已覆盖"
  echo "detected_paths=$([ -f "$CFG/paths.state" ] && tr '\n' ' ' < "$CFG/paths.state" || echo 未探测)"
  echo "early_state=$([ -f "$CFG/early.state" ] && cat "$CFG/early.state" || echo 未执行)"
  [ -f "$LOG" ] && tail -n 8 "$LOG"
}

case "$1" in
  apply) apply "$2" ;;
  revert) revert ;;
  status) status ;;
  list) echo "aurora abyss minimal nebula" ;;
  verify) for p in aurora abyss minimal nebula; do verify "$(preset_zip "$p")"; done ;;
  bind) sh "$MOD/bin/mount.sh" remount ;;
  unbind) sh "$MOD/bin/mount.sh" unbind ;;
  probe) sh "$MOD/bin/mount.sh" probe ;;
  mount) sh "$MOD/bin/mount.sh" status ;;
  preview) shift; sh "$MOD/bin/preview.sh" "$@" ;;
  *) echo "usage: bootanim.sh apply [preset] | revert | status | list | verify | bind | unbind | probe | mount | preview <preset|zip> [secs]" ;;
esac
