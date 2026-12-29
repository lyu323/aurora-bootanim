#!/system/bin/sh
# 卸载时先解除本模块的 bind 覆盖，再清理自身配置；系统分区从未被改写。
MOD=/data/adb/modules/aurora_bootanim
[ -f "$MOD/bin/mount.sh" ] && sh "$MOD/bin/mount.sh" unbind 2>/dev/null
[ -f "$MOD/bin/preview.sh" ] && sh "$MOD/bin/preview.sh" --stop 2>/dev/null
rm -rf /data/adb/aurora_bootanim /data/local/aurora_bootanim_preview.zip 2>/dev/null
