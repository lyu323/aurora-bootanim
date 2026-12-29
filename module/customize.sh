#!/system/bin/sh
# 安装期：备份原动画、按配置铺一份预设到 systemless 目录。不改系统分区、不刷 boot/splash。
CFG=/data/adb/aurora_bootanim
mkdir -p "$CFG/backup" "$MODPATH/system/media" 2>/dev/null
[ -f "$CFG/bootanim.conf" ] || cp "$MODPATH/config/bootanim.conf" "$CFG/bootanim.conf" 2>/dev/null
chmod 644 "$CFG/bootanim.conf" 2>/dev/null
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
  "$MODPATH/action.sh" "$MODPATH/service.sh" "$MODPATH/boot-completed.sh" "$MODPATH/uninstall.sh" 2>/dev/null
[ -f "$CFG/action.conf" ] || printf 'ACTION=cycle\n' > "$CFG/action.conf" 2>/dev/null

ui_print " 极光开机动画 AuroraBootAnim v1.4.0"
ui_print " - 360x800 / 30fps，96 帧/套，ZIP 为存储模式"
ui_print " - systemless 覆盖 system/media/bootanimation.zip"
ui_print " - 原动画已备份至 /data/adb/aurora_bootanim/backup/"
ui_print " - 切换：sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply abyss"
ui_print " - 执行按钮：轮换到下一套并预览（WebUI < > 里可任选一套切换）"
ui_print " - 软重启并播放：sh /data/adb/modules/aurora_bootanim/bin/softboot.sh abyss"
ui_print " - 临时root预览：sh /data/adb/modules/aurora_bootanim/bin/preview.sh aurora 5"
ui_print " - 只换第二屏动画，不动第一屏 splash；OTA 前请先卸载本模块"
# KSU 3.x 的 system/ 挂载由 metamodule 负责；本版 service.sh 用调试属性做兜底，不受影响
[ -d /data/adb/metamodule ] || ui_print " 提示：未装 metamodule，已自动启用「调试属性 + 软重启守护」双通道"
ui_print " - 更新检查：module.prop 的 updateJson 已配置，管理器可显示「更新」"
ui_print " - WebUI 一键诊断：可见 systemless / 调试属性 / zygote / 守护心跳"
ui_print " - 守护模式：SOFTBOOT_GUARD=1 常驻 / 2 限时10分钟 / 0 关闭（WebUI 可切）"
