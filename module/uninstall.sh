#!/system/bin/sh
# 卸载时统一收尾（拆 bind / 复位退出标志 / 清锁），再清理自身配置；系统分区从未被改写。
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
[ -f "$MOD/bin/release.sh" ] && sh "$MOD/bin/release.sh" 2>/dev/null
# 拆掉开机后盖的原厂回填层（挂载随重启也会自动消失，这里主动清理）
if [ -f "$CFG/restore.bound" ]; then
  while read -r f; do
    [ -n "$f" ] || continue
    umount "$f" 2>/dev/null
  done < "$CFG/restore.bound"
fi
# 复位官方禁播开关，避免卸载后 ROM 彻底不播任何开机动画
setprop debug.sf.nobootanimation 0 2>/dev/null
[ -f "$MOD/bin/preview.sh" ] && sh "$MOD/bin/preview.sh" --stop 2>/dev/null
rm -rf /data/adb/aurora_bootanim /data/local/aurora_bootanim_preview.zip 2>/dev/null
