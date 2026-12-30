#!/system/bin/sh
# 安装期：备份原动画、按配置铺一份预设到 systemless 目录。不改系统分区、不刷 boot/splash。
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG/backup" "$MODPATH/system/media" 2>/dev/null
[ -f "$CFG/bootanim.conf" ] || cp "$MODPATH/config/bootanim.conf" "$CFG/bootanim.conf" 2>/dev/null
chmod 644 "$CFG/bootanim.conf" 2>/dev/null
# v2.1.0 关键修复：覆盖安装会保留旧版 bootanim.conf，其中 SOFTBOOT_GUARD=1
# 会让「默认关闭自动播放」形同虚设 —— 这正是重复反馈误触发的隐藏原因之一。
# 升级时强制把守护归零（保留用户选的 PRESET）；想开启可在 WebUI 手动打开。
if grep -q '^SOFTBOOT_GUARD=' "$CFG/bootanim.conf" 2>/dev/null; then
  sed -i 's/^SOFTBOOT_GUARD=.*/SOFTBOOT_GUARD=0/' "$CFG/bootanim.conf" 2>/dev/null
else
  echo 'SOFTBOOT_GUARD=0' >> "$CFG/bootanim.conf" 2>/dev/null
fi
# 清理可能残留的 bind / 锁 / 状态，避免升级后旧覆盖层继续挂着
rmdir "$CFG/preview.lock" 2>/dev/null
# 拆掉旧版可能残留的原厂回填层
if [ -f "$CFG/restore.bound" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    umount "$f" 2>/dev/null
  done < "$CFG/restore.bound"
fi
rm -f "$CFG/bind.state" "$CFG/bind.count" "$CFG/bind.at" "$CFG/preview.bound" \
      "$CFG/restore.bound" "$CFG/release.state" "$CFG/boot.state" "$CFG/guard.state" 2>/dev/null
sh "$MODPATH/bin/release.sh" >/dev/null 2>&1
# 安装完成到下次开机之间不该禁播；开机前 post-fs-data.sh 会再确认一次
setprop debug.sf.nobootanimation 0 2>/dev/null
[ -f /system/media/bootanimation.zip ] && [ ! -f "$CFG/backup/bootanimation.zip" ] && \
  cp -f /system/media/bootanimation.zip "$CFG/backup/bootanimation.zip" 2>/dev/null

P=$(grep -E '^PRESET=' "$CFG/bootanim.conf" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r')
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac
SRC="$MODPATH/presets/bootanimation-$P.zip"
if [ -f "$SRC" ]; then
  cp -f "$SRC" "$MODPATH/system/media/bootanimation.zip" 2>/dev/null
  chmod 644 "$MODPATH/system/media/bootanimation.zip" 2>/dev/null
  ui_print " 已启用预设：$P"
else
  ui_print " 警告：预设包缺失，模块不会覆盖开机动画"
fi
chmod 755 "$MODPATH/bin/bootanim.sh" "$MODPATH/bin/preview.sh" "$MODPATH/bin/softboot.sh" \
  "$MODPATH/bin/mount.sh" "$MODPATH/bin/diag.sh" "$MODPATH/bin/release.sh" "$MODPATH/bin/verifyboot.sh" "$MODPATH/post-fs-data.sh" \
  "$MODPATH/action.sh" "$MODPATH/service.sh" "$MODPATH/boot-completed.sh" "$MODPATH/uninstall.sh" 2>/dev/null
# 安装期就探测本机 bootanimation 真实读取路径，写 paths.state 供开机早期脚本使用
sh "$MODPATH/bin/mount.sh" probe >/dev/null 2>&1
[ -f "$CFG/action.conf" ] || printf 'ACTION=cycle\n' > "$CFG/action.conf" 2>/dev/null

ui_print " 极光开机动画 AuroraBootAnim v2.1.0"
ui_print " - 360x800 / 30fps，96 帧/套，ZIP 为存储模式"
ui_print " - v2.1.0 轻量化：单帧 ~62KB（旧版 ~148KB），开机更流畅不卡顿"
ui_print " - post-fs-data 早期 bind 覆盖真实路径（不依赖 metamodule）"
ui_print " - 探测到 $(wc -l < "$CFG/paths.state" 2>/dev/null || echo 0) 个候选动画路径，见 WebUI 诊断"
ui_print " - 原动画已备份至 /data/adb/aurora_bootanim/backup/"
ui_print " - 切换：sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss"
ui_print " - 执行按钮：轮换到下一套并预览（WebUI < > 里可任选一套切换）"
ui_print " - 软重启并播放：sh /data/adb/modules/aurora_bootanim/bin/softboot.sh abyss"
ui_print " - 临时root预览：sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5"
ui_print " - 只换第二屏动画，不动第一屏 splash；OTA 前请先卸载本模块"
ui_print " - 关键：bootanim 在 SurfaceFlinger 后立刻读 zip，service.sh 太晚；"
ui_print "   本版改在 post-fs-data（开机动画前）bind，AOSP 无 debug.bootanimation.path"
[ -d /data/adb/metamodule ] || ui_print " 提示：未装 metamodule 也能生效（走早期 bind）"
ui_print " - 更新检查：module.prop 的 updateJson 已配置，管理器可显示「更新」"
ui_print " - WebUI 一键诊断：真实路径 / bind 状态 / 早期阶段 / 守护心跳"
ui_print " - 重启没效果？点 WebUI「检查重启生效链」看 bound_ok 与完整判定"
ui_print " - v2.1.0 彻底防误触发：统一收尾由 service.sh 独立完成，KSU/Magisk 通用"
ui_print " - 覆盖安装已强制把自动播放归零；预览加 trap，被杀不留残留"
ui_print " - 自动播放默认关闭（0 推荐 / 1 完整软重启才播 / 2 限时）；想看请点「软重启并播放」"
ui_print " - 电影感画面：主题色扫光带 + 双层刻度环 + 眉标题，仍 30fps 不卡顿"
