#!/system/bin/sh
# 安装期：备份原动画、按配置铺一份预设到 systemless 目录。不改系统分区、不刷 boot/splash。
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG/backup" "$MODPATH/system/media" 2>/dev/null
[ -f "$CFG/bootanim.conf" ] || cp "$MODPATH/config/bootanim.conf" "$CFG/bootanim.conf" 2>/dev/null
chmod 644 "$CFG/bootanim.conf" 2>/dev/null
[ -f /system/media/bootanimation.zip ] && [ ! -f "$CFG/backup/bootanimation.zip" ] && \
  cp -f /system/media/bootanimation.zip "$CFG/backup/bootanimation.zip" 2>/dev/null

P=$(grep -E '^PRESET=' "$CFG/bootanim.conf" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r')
case "$P" in aurora|abyss|minimal) ;; *) P=aurora ;; esac
SRC="$MODPATH/presets/bootanimation-$P.zip"
if [ -f "$SRC" ]; then
  cp -f "$SRC" "$MODPATH/system/media/bootanimation.zip" 2>/dev/null
  chmod 644 "$MODPATH/system/media/bootanimation.zip" 2>/dev/null
  ui_print " 已启用预设：$P"
else
  ui_print " 警告：预设包缺失，模块不会覆盖开机动画"
fi
chmod 755 "$MODPATH/bin/bootanim.sh" "$MODPATH/bin/preview.sh" "$MODPATH/uninstall.sh" 2>/dev/null

ui_print " 极光开机动画 AuroraBootAnim v1.1.0"
ui_print " - 540x1200 / 30fps，96 帧/套，ZIP 为存储模式"
ui_print " - systemless 覆盖 system/media/bootanimation.zip"
ui_print " - 原动画已备份至 /data/adb/aurora_bootanim/backup/"
ui_print " - 切换：sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss"
ui_print " - 临时root/软重启预览：sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5"
ui_print " - 只换第二屏动画，不动第一屏 splash；OTA 前请先卸载本模块"
# KernelSU 3.x 起 system/ 挂载由 metamodule 负责，这里只提示不阻断，避免不同实现误判
[ -d /data/adb/metamodule ] || ui_print " 提示：KSU 3.x 若动画不生效，请确认已装 metamodule 并重启"
