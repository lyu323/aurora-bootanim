#!/system/bin/sh
# 极光开机动画 · 早期挂载（KernelSU 官方 post-fs-data 阶段）
#
# 官方「救砖」文档明确 on_post_fs_data 发生在 **开机动画前**；SurfaceFlinger 在 init
# 早期拉起 bootanim，而 late_start 的 service.sh 与开机并行、来不及影响本次动画。
# 所以真正要赶在动画前完成的是这里：探测真实路径 + bind 覆盖。
#
# 阻塞阶段有 10s 超时，脚本必须极轻量：不 sleep、不循环、不联网、不写系统分区。
set +e
MODDIR=${0%/*}
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG" 2>/dev/null

# 1) 探测这台机器 bootanimation 实际会读哪些文件
sh "$MODDIR/bin/mount.sh" probe 2>/dev/null

# 2) 备份原厂动画（必须在 bind 之前，否则读到的就是自定义包）
if [ ! -f "$CFG/backup/bootanimation.zip" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    cp -f "$f" "$CFG/backup/bootanimation.zip" 2>/dev/null && break
  done < "$CFG/paths.state"
fi

# 3) 开机动画前完成 systemless bind 覆盖（不依赖 metamodule、不改分区）
echo "$(date '+%m-%d %H:%M:%S')" > "$CFG/bind.at" 2>/dev/null
sh "$MODDIR/bin/mount.sh" bind 2>/dev/null

echo "post_fs_data done $(date '+%m-%d %H:%M:%S')" > "$CFG/early.state" 2>/dev/null
