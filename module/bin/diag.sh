#!/system/bin/sh
# 极光开机动画 · 一键诊断（WebUI 与终端共用）
#
# 把「动画为什么没生效」需要看的东西一次列全：预设、两套通道、zygote、守护心跳、
# 开机完成钩子、metamodule、备份与判定结论。纯只读 + 自身脚本 status，不写系统分区。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf

echo "=== AuroraBootAnim 一键诊断 ==="
echo "module_version=$(grep '^version=' "$MOD/module.prop" 2>/dev/null | cut -d= -f2-)"
echo "preset=$(grep '^PRESET=' "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' \"\r')"
echo "guard=$(grep '^SOFTBOOT_GUARD=' "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' \"\r')"
echo "action=$(grep '^ACTION=' "$CFG/action.conf" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' \"\r')"
echo "guard_heartbeat=$([ -f "$CFG/guard.state" ] && cat "$CFG/guard.state" || echo 无)"
echo "boot_state=$([ -f "$CFG/boot.state" ] && cat "$CFG/boot.state" | tr '\n' ' ' || echo 无)"
echo "systemless_override=$([ -f "$MOD/system/media/bootanimation.zip" ] && wc -c < "$MOD/system/media/bootanimation.zip" || echo 缺失)"
echo "system_file=$([ -f /system/media/bootanimation.zip ] && wc -c < /system/media/bootanimation.zip || echo 不存在)"
echo "debug_path=$(getprop debug.bootanimation.path 2>/dev/null)"
echo "bootanim_svc=$(getprop init.svc.bootanim 2>/dev/null)"
echo "zygote_svc=$(getprop init.svc.zygote 2>/dev/null)"
echo "zygote_pid=$(pidof zygote64 zygote 2>/dev/null | tr ' ' ',')"
echo "boot_completed=$(getprop sys.boot_completed 2>/dev/null)"
echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
echo "=== 判定 ==="
if [ -n "$(getprop debug.bootanimation.path 2>/dev/null)" ]; then
  echo "调试属性通道：已启用（不依赖 metamodule）"
else
  echo "调试属性通道：未设置 → 执行 service.sh 或完整重启一次"
fi
if [ -f "$MOD/system/media/bootanimation.zip" ]; then
  echo "systemless 覆盖：已就位（KSU 3.x 需 metamodule 才挂载）"
else
  echo "systemless 覆盖：缺失 → 在 WebUI 点一次「设为开机动画」"
fi
if [ -f "$CFG/backup/bootanimation.zip" ]; then
  echo "原厂动画备份：已保存，可随时还原"
fi
echo "第一屏厂商 logo 属 splash 分区，不在替换范围"
sh "$MOD/bin/bootanim.sh" status 2>/dev/null
