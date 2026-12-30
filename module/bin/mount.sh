#!/system/bin/sh
# 极光开机动画 · 真实路径探测 + 早期 bind 覆盖（核心修复）
#
# 为什么需要它（v1.5.0）：
#  AOSP BootAnimation.cpp 用的是固定的候选路径数组，优先级
#    /apex/com.android.bootanimation/etc/bootanimation.zip
#    /product/media/bootanimation[-dark].zip
#    /oem/media/bootanimation.zip
#    /system/media/bootanimation-encrypted.zip (vold.decrypt=1 时)
#    /system/media/bootanimation.zip
#  并且 **没有 debug.bootanimation.path 这个属性**（bootanimation_main.cpp 只读
#  debug.sf.nobootanimation）。只往模块 system/media 放一个文件、或 late_start 的
#  service.sh 里设属性，都赶不上 bootanim 在 SurfaceFlinger 之后立刻打开 zip。
#
# 本脚本在 post-fs-data（开机动画前、阻塞但极轻量）执行：
#   1) strings /system/bin/bootanimation 取出这台机器编译进去的候选路径
#   2) 合并已知候选，挑出真实存在且可读的文件
#   3) 把模块内当前预设 zip 用 mount -o bind 覆盖到这些路径（systemless，不写分区）
#   4) 记录 bind.state 供诊断 / 卸载回滚；重启后挂载自动消失，天然可逆
#
# 用法: mount.sh probe | bind | unbind | remount | status
# 安全边界：只读探测、只读 bind（不 remount rw）、不改 SELinux/温控、不刷 boot/splash、
#   不联网、不装二进制、不 sleep 不循环（KSU post-fs-data 有 10s 超时）。
set +e
MOD=${0%/bin/mount.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
mkdir -p "$CFG" 2>/dev/null
STATE=$CFG/paths.state
BOUND=$CFG/bind.state

getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac

# 源固定为模块内 systemless 预置文件（KSU 安装器给 system/ 下文件设 system_file 标签，
# bootanim 的 graphics 域可读）；没有它时退回 presets 包。
ZIP="$MOD/system/media/bootanimation.zip"
[ -f "$ZIP" ] || ZIP="$MOD/presets/bootanimation-$P.zip"

# 这台机器 bootanimation 二进制里编译进去的候选路径（最权威）
probe() {
  {
    BB=/data/adb/ksu/bin/busybox
    [ -x "$BB" ] || BB=''
    ${BB:+$BB }strings /system/bin/bootanimation 2>/dev/null | grep -E '^/[a-zA-Z0-9_./-]*bootanimation[^ ]*\.zip$'
    ${BB:+$BB }strings /system/bin/bootanimation 2>/dev/null | grep -E '^/[a-zA-Z0-9_./-]*bootanimation/$'
    for f in /apex/com.android.bootanimation/etc/bootanimation.zip \
             /product/media/bootanimation-dark.zip /product/media/bootanimation.zip \
             /oem/media/bootanimation.zip /system/media/bootanimation-encrypted.zip \
             /system/media/bootanimation.zip /my_product/media/bootanimation.zip \
             /vendor/media/bootanimation.zip /cust/media/bootanimation.zip; do
      echo "$f"
    done
  } 2>/dev/null | sort -u | while read -r f; do
    [ -f "$f" ] && echo "$f"
  done > "$STATE"
  echo "探测到 $(wc -l < "$STATE") 个真实存在的动画路径：" >&2
  cat "$STATE" >&2
}

# v2.1.0：内容指纹替代「大小相同即跳过」
# 旧判断 stat -c %s 相等就认为 metamodule 已挂同一文件而跳过。在 v2.0.0 引入
# 原厂回填 / systemless overlay 后不再可靠：原厂包可能与自研包恰好同大小、
# overlay 挂的可能是上一次的旧预设、或回填层还没拆干净 —— 任何一次误判都让
# 开机早期不执行 bind，表现为「完整重启 / 硬重启后还是原来的动画」。
# cksum 是 Android toybox 自带，输出 CRC+字节数；不可用时退回大小。
sig() {
  [ -f "$1" ] || return 1
  o=$(cksum "$1" 2>/dev/null) || o=''
  if [ -n "$o" ]; then
    echo "$o" | cut -d' ' -f1-2 | tr ' ' ':'
  else
    stat -c 'size:%s' "$1" 2>/dev/null
  fi
}

# 只 bind 到「真实存在」的目标文件，绝不新建文件、绝不 remount 分区
bind_all() {
  FORCE=${1:-0}
  [ -f "$ZIP" ] || { echo "源动画缺失：$ZIP" >&2; return 1; }
  [ -f "$STATE" ] || probe
  WANT=$(sig "$ZIP")
  [ "$FORCE" = "1" ] && unbind_all >/dev/null 2>&1   # 先拆本模块旧层，避免叠加
  : > "$BOUND" 2>/dev/null
  n=0
  while read -r f; do
    [ -f "$f" ] || continue
    # 非强制时：内容指纹真的一致才跳过（大小相同不算）
    if [ "$FORCE" = "0" ] && [ "$(sig "$f" 2>/dev/null)" = "$WANT" ]; then
      echo "已与预设一致，跳过: $f" >&2
      continue
    fi
    if mount -o bind "$ZIP" "$f" 2>/dev/null; then
      echo "$f" >> "$BOUND"
      n=$((n+1))
      echo "bind OK: $f" >&2
    else
      echo "bind 失败（跳过）: $f" >&2
    fi
  done < "$STATE"
  echo "$n" > "$CFG/bind.count" 2>/dev/null
  echo "本次 bind 覆盖 $n 个路径" >&2
  return 0
}

# 开机早期自检：逐个真实路径确认当前内容确实是自研包。
# 结果写 early.check，诊断/WebUI 能直接看出「重启没效果」是没挂上还是 ROM 没读。
verify_boot() {
  WANT=$(sig "$ZIP")
  ok=0; total=0
  : > "$CFG/early.check" 2>/dev/null
  [ -f "$STATE" ] || probe
  while read -r f; do
    [ -f "$f" ] || continue
    total=$((total+1))
    if [ "$(sig "$f" 2>/dev/null)" = "$WANT" ]; then
      ok=$((ok+1)); echo "OK $f" >> "$CFG/early.check"
    else
      echo "MISS $f" >> "$CFG/early.check"
    fi
  done < "$STATE"
  echo "bound_ok=$ok/$total" >> "$CFG/early.check"
  echo "bound_ok=$ok/$total (自研包指纹 $WANT)" >&2
  cat "$CFG/early.check" >&2
}

unbind_all() {
  n=0
  if [ -f "$BOUND" ]; then
    # 每个目标只 bind 一次，正序 umount 即可（不用 tac，Android toybox 无此命令）
    while read -r f; do
      [ -n "$f" ] || continue
      umount "$f" 2>/dev/null && n=$((n+1))
    done < "$BOUND"
    : > "$BOUND" 2>/dev/null
  fi
  # 状态对齐：诊断/boot-completed 读 bind.count，解除后必须归零
  echo 0 > "$CFG/bind.count" 2>/dev/null
  echo "已解除 bind 覆盖（挂载随重启也会自动消失）" >&2
}

status() {
  echo "preset=$P"
  echo "source=$ZIP ($([ -f "$ZIP" ] && wc -c < "$ZIP" || echo 缺失) bytes)"
  echo "paths_detected=$([ -f "$STATE" ] && tr '\n' ' ' < "$STATE" || echo 未探测)"
  echo "bound=$([ -f "$BOUND" ] && tr '\n' ' ' < "$BOUND" || echo 无)"
  echo "bound_count=$(cat "$CFG/bind.count" 2>/dev/null || echo 0)"
  [ -f "$STATE" ] && while read -r f; do echo "  $f = $(stat -c %s "$f" 2>/dev/null || echo 不可读) bytes"; done < "$STATE"
  echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
}

case "$1" in
  probe) probe ;;
  bind) bind_all 0 ;;
  bind-force) bind_all 1 ;;
  verify-boot) verify_boot ;;
  unbind) unbind_all ;;
  remount) unbind_all; bind_all 1 ;;
  status|*) status ;;
esac
