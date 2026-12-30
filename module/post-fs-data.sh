#!/system/bin/sh
# 极光开机动画 · 早期挂载（KernelSU 官方 post-fs-data 阶段）
#
# 官方「救砖」文档明确 on_post_fs_data 发生在 **开机动画前**；SurfaceFlinger 在 init
# 早期拉起 bootanim，而 late_start 的 service.sh 与开机并行、来不及影响本次动画。
#
# v2.0.0：开机动画前必须把 debug.sf.nobootanimation 复位为 0。
#   release.sh 在开机完成后会置 1（防亮屏/解锁误播），若不在这里置 0，
#   下次完整开机时 AOSP bootanimation_main.cpp 会直接退出，连正常开机动画都没了。
#   同时拆掉上次开机收尾时盖的「原厂回填层」restore.bound，再挂自研包。
#
# 阻塞阶段有 10s 超时，脚本必须极轻量：不 sleep、不循环、不联网、不写系统分区。
set +e
MODDIR=${0%/*}
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG" 2>/dev/null

# 0) 复位官方禁播开关 + 退出标志，保证本次开机动画能正常播一次
setprop debug.sf.nobootanimation 0 2>/dev/null
setprop service.bootanim.exit 0 2>/dev/null

# 1) 拆掉上次开机收尾盖上的原厂回填层（避免叠加，极轻量）
if [ -f "$CFG/restore.bound" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    umount "$f" 2>/dev/null
  done < "$CFG/restore.bound"
  : > "$CFG/restore.bound" 2>/dev/null
fi

# 2) 探测这台机器 bootanimation 实际会读哪些文件
sh "$MODDIR/bin/mount.sh" probe 2>/dev/null

# 3) 备份原厂动画（必须在 bind 之前，否则读到的就是自定义包）
if [ ! -f "$CFG/backup/bootanimation.zip" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    cp -f "$f" "$CFG/backup/bootanimation.zip" 2>/dev/null && break
  done < "$CFG/paths.state"
fi

# 4) 开机动画前完成 systemless bind 覆盖（不依赖 metamodule、不改分区）
#    v2.1.0：改用强制模式 + 内容指纹。旧版「大小相同就跳过」在 metamodule
#    overlay / 原厂回填层存在时会误判，跳过本次 bind → 硬重启后仍是原厂动画。
echo "$(date '+%m-%d %H:%M:%S')" > "$CFG/bind.at" 2>/dev/null
sh "$MODDIR/bin/mount.sh" bind-force 2>/dev/null

# 5) 挂完立刻自检，确认真实路径读到的确实是自研包（写 early.check）
sh "$MODDIR/bin/mount.sh" verify-boot 2>/dev/null

echo "post_fs_data done $(date '+%m-%d %H:%M:%S')" > "$CFG/early.state" 2>/dev/null
