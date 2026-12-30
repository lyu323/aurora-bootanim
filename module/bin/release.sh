#!/system/bin/sh
# 极光开机动画 · 统一收尾（v1.9.0 核心：把覆盖窗口压到最短）
#
# 为什么需要独立脚本：
#   v1.7/v1.8 把「释放 bind + 复位退出标志」只放在 KernelSU 专有的
#   boot-completed.sh 里。Magisk / APatch 没有这个官方钩子（它们的模块规范只有
#   post-fs-data.sh / service.sh），刷 MAGISK-ONLY 包时该钩子永远不执行，
#   开机早期的 bind 就一直挂着 → 亮屏、解锁、SurfaceFlinger 重启时系统再次
#   ctl.start bootanim，又把自研动画播一遍，即「莫名其妙显示动画」。
#   另外 preview.sh 若异常被杀会残留 service.bootanim.exit=0 与一层 bind，
#   之后任何一次 bootanim 拉起都会循环不停。
#
# 本脚本由 service.sh（跨 KSU/Magisk/APatch 通用）、boot-completed.sh（KSU 更早
#   触发，双保险）、uninstall.sh 共同调用，做同一套幂等收尾：
#     ① 拆掉预览层 bind 与开机层 bind（按各自状态文件，顺序无所谓，umount 到干净）
#     ② 清残留 preview.lock
#     ③ service.bootanim.exit 复位 1（AOSP checkExit 的退出标志）
#     ④ 写 release.state，记录覆盖暴露时长
#
# 幂等、非常驻、不循环、联网/系统分区/SELinux 一律不碰。
set +e
MOD=${0%/bin/release.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG" 2>/dev/null
# 记录本次是否真的存在本模块的 bind 层（清零前取样，供二次巡检门控）
HAD_LAYERS=0
[ -s "$CFG/bind.state" ] && HAD_LAYERS=1
[ -s "$CFG/preview.bound" ] && HAD_LAYERS=1
N=$(cat "$CFG/bind.count" 2>/dev/null)
[ "${N:-0}" -gt 0 ] 2>/dev/null && HAD_LAYERS=1

# ① 预览层：先置退出标志，让正在播的 bootanim 立刻收到 checkExit
setprop service.bootanim.exit 1 2>/dev/null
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

# ③ 二次巡检：仅当本次确实存在本模块的 bind 层时才做。
#    若某层没被记进状态文件，目标文件大小仍等于自研包，再 umount 一次；
#    无本模块覆盖时绝不碰任何挂载（避免误拆系统自己的 overlay）。
SZ=$(stat -c %s "$MOD/system/media/bootanimation.zip" 2>/dev/null || echo 0)
if [ "$HAD_LAYERS" = "1" ] && [ "$SZ" -gt 0 ] && [ -f "$CFG/paths.state" ]; then
  while read -r f; do
    [ -f "$f" ] || continue
    [ "$(stat -c %s "$f" 2>/dev/null)" = "$SZ" ] && umount "$f" 2>/dev/null
  done < "$CFG/paths.state"
fi

# ④ 再复位一次（防止上面任何一步被 ROM 的属性触发器改回 0）
setprop service.bootanim.exit 1 2>/dev/null

# ⑤ 写状态，诊断里能看到「覆盖只在开机阶段存在」
AT=$(cat "$CFG/bind.at" 2>/dev/null || echo 未知)
{
  echo "released_at=$(date '+%m-%d %H:%M:%S')"
  echo "bound_at=$AT"
  echo "exit_flag=1"
  echo "layers_cleared=$HAD_LAYERS"
} > "$CFG/release.state" 2>/dev/null

echo "[AuroraRelease] 已释放全部 bind 层并复位退出标志（防亮屏/解锁误显示）"
