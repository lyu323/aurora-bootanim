#!/system/bin/sh
# 极光开机动画 · 统一收尾 v2.0.0（只在开机播一次的系统级保证）
#
# v2.0.0 新发现的三处漏洞（v1.9 没兜住）：
#   A) 守护默认关闭（SOFTBOOT_GUARD=0）时 service.sh 直接 exit 0，所谓
#      「持续看门」根本没跑；service.bootanim.exit 被 ROM 属性触发器改回 0
#      也不会有人复位。
#   B) 只拆了 bind 层，没处理 **metamodule / systemless overlay**：安装期铺在
#      $MOD/system/media/bootanimation.zip 的文件会被 Hybrid Mount 等挂到真实
#      路径上，这个挂载开机后一直存在、不受 bind.state 管 → 亮屏/解锁被
#      ctl.start bootanim 时读到的仍是自研包。
#   C) 厂商私有 bootanimation 实现未必读 service.bootanim.exit，单纯复位标志
#      不足以阻止「又播一遍」。
#
# 现在的三层保证（全部幂等、可逆）：
#   ① 官方开关：debug.sf.nobootanimation=1（AOSP bootanimation_main.cpp 读取，
#      置 1 后任何 ctl.start bootanim 直接退出）。开机前由 post-fs-data.sh 置 0
#      保证开机那次能播，开机完成后这里置 1，之后亮屏/解锁一律不播。
#      preview.sh / softboot.sh 主动播放前临时置 0、播完置回 1。
#   ② 原厂回填：若真实路径当前内容仍是自研包（bind 残留或 metamodule overlay），
#      用安装期备份的原厂 zip 再 bind 一层盖住，记 restore.bound；
#      下次开机 post-fs-data.sh 先拆这一层再挂自研包。私有实现不认属性也会读到原厂。
#   ③ 拆预览层/开机层/二次巡检、清锁、service.bootanim.exit=1 全部保留。
#
# 由 service.sh（跨 KSU/Magisk/APatch）、boot-completed.sh（KSU 加速）、
# uninstall.sh 共同调用。不联网、不写系统分区、不改 SELinux/温控。
set +e
MOD=${0%/bin/release.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG" 2>/dev/null

# v2.1.0 门控：绝不在开机完成前禁播。
#   v2.0.0 的 release.sh 一被调用就置 debug.sf.nobootanimation=1 / exit=1。
#   若 KSU 的 boot-completed.sh 触发早于本次 bootanim 播完，或用户在开机阶段
#   点了 WebUI「立即收尾」，本次开机动画会被当场掐掉 —— 表现就是
#   「硬重启 / 重启之后没效果」。只有 sys.boot_completed=1 才允许收尾。
if [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; then
  echo "[AuroraRelease] 开机未完成，拒绝收尾（避免禁播本次开机动画）"
  exit 0
fi

# 内容指纹（与 mount.sh 的 sig 同口径）：cksum 优先，回退大小
sig() {
  [ -f "$1" ] || return 1
  o=$(cksum "$1" 2>/dev/null) || o=''
  if [ -n "$o" ]; then echo "$o" | cut -d' ' -f1-2 | tr ' ' ':'
  else stat -c 'size:%s' "$1" 2>/dev/null; fi
}

# 记录本次是否真的存在本模块的 bind 层（清零前取样，供二次巡检门控）
HAD_LAYERS=0
[ -s "$CFG/bind.state" ] && HAD_LAYERS=1
[ -s "$CFG/preview.bound" ] && HAD_LAYERS=1
N=$(cat "$CFG/bind.count" 2>/dev/null)
[ "${N:-0}" -gt 0 ] 2>/dev/null && HAD_LAYERS=1

# ① 先让正在播的 bootanim 立刻 checkExit，再置官方禁播开关
setprop service.bootanim.exit 1 2>/dev/null
setprop debug.sf.nobootanimation 1 2>/dev/null

if [ -f "$CFG/preview.bound" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    umount "$f" 2>/dev/null
  done < "$CFG/preview.bound"
  : > "$CFG/preview.bound" 2>/dev/null
fi
rmdir "$CFG/preview.lock" 2>/dev/null

# ② 开机层：mount.sh unbind 会拆 bind.state 里每一条并归零 bind.count
[ -f "$MOD/bin/mount.sh" ] && sh "$MOD/bin/mount.sh" unbind >/dev/null 2>&1

# ③ 二次巡检：仅当本次确实存在本模块的 bind 层时才做，避免误拆系统 overlay
WANT=$(sig "$MOD/system/media/bootanimation.zip" 2>/dev/null)
if [ "$HAD_LAYERS" = "1" ] && [ -n "$WANT" ] && [ -f "$CFG/paths.state" ]; then
  while read -r f; do
    [ -f "$f" ] || continue
    [ "$(sig "$f" 2>/dev/null)" = "$WANT" ] && umount "$f" 2>/dev/null
  done < "$CFG/paths.state"
fi

# ④ 原厂回填（关键）：处理 metamodule / systemless overlay
#    拆完 bind 后若真实路径内容仍等于自研包，说明还有一层系统级挂载。
#    用安装期保存的原厂备份盖住它，让私有 bootanimation 实现也读到原厂。
#    v2.1.0 改用内容指纹，不再靠大小相等猜测。
RESTORE="$CFG/backup/bootanimation.zip"
: > "$CFG/restore.bound" 2>/dev/null
RN=0
if [ -n "$WANT" ] && [ -f "$RESTORE" ] && [ -f "$CFG/paths.state" ]; then
  while read -r f; do
    [ -f "$f" ] || continue
    [ "$(sig "$f" 2>/dev/null)" != "$WANT" ] && continue
    if mount -o bind "$RESTORE" "$f" 2>/dev/null; then
      echo "$f" >> "$CFG/restore.bound"
      RN=$((RN+1))
    fi
  done < "$CFG/paths.state"
fi

# ⑤ 再复位一次（防止上面任何一步被 ROM 的属性触发器改回 0）
setprop service.bootanim.exit 1 2>/dev/null
setprop debug.sf.nobootanimation 1 2>/dev/null

# ⑥ 写状态，诊断里能看到「覆盖只在开机阶段存在」
AT=$(cat "$CFG/bind.at" 2>/dev/null || echo 未知)
{
  echo "released_at=$(date '+%m-%d %H:%M:%S')"
  echo "bound_at=$AT"
  echo "exit_flag=1"
  echo "nobootanimation=1"
  echo "restore_layers=$RN"
  echo "layers_cleared=$HAD_LAYERS"
} > "$CFG/release.state" 2>/dev/null

echo "[AuroraRelease] 已释放全部 bind、回填 $RN 层原厂、置 nobootanimation=1（只在开机播一次）"
