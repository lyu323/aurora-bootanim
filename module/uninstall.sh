#!/system/bin/sh
# 卸载时只清理自身配置；systemless 覆盖随模块移除自动消失，系统分区从未被改写。
rm -rf /data/adb/aurora_bootanim 2>/dev/null
