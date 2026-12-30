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
echo "legacy_prop=$(getprop debug.bootanimation.path 2>/dev/null)（AOSP 无此属性，应为旧版残留空值）"
echo "bootanim_svc=$(getprop init.svc.bootanim 2>/dev/null)"
echo "zygote_svc=$(getprop init.svc.zygote 2>/dev/null)"
echo "zygote_pid=$(pidof zygote64 zygote 2>/dev/null | tr ' ' ',')"
echo "boot_completed=$(getprop sys.boot_completed 2>/dev/null)"
echo "metamodule=$([ -d /data/adb/metamodule ] && echo 已安装 || echo 未安装)"
echo "detected_paths=$([ -f "$CFG/paths.state" ] && tr '\n' ' ' < "$CFG/paths.state" || echo 未探测)"
echo "bound_paths=$([ -f "$CFG/bind.state" ] && tr '\n' ' ' < "$CFG/bind.state" || echo 无)"
echo "bound_count=$(cat "$CFG/bind.count" 2>/dev/null || echo 0)"
echo "early_state=$([ -f "$CFG/early.state" ] && cat "$CFG/early.state" || echo 未执行)"
echo "exit_flag=$(getprop service.bootanim.exit 2>/dev/null)"
echo "nobootanimation=$(getprop debug.sf.nobootanimation 2>/dev/null)（1=开机后禁播，正常）"
echo "restore_layers=$([ -f "$CFG/restore.bound" ] && wc -l < "$CFG/restore.bound" || echo 0)"
echo "early_check=$([ -f "$CFG/early.check" ] && tr '\n' ' ' < "$CFG/early.check" || echo 无自检记录)"
echo "preview_lock=$([ -d "$CFG/preview.lock" ] && echo 占用中 || echo 空闲)"
echo "release_state=$([ -f "$CFG/release.state" ] && tr '\n' ' ' < "$CFG/release.state" || echo 未收尾)"
echo "bind_at=$([ -f "$CFG/bind.at" ] && cat "$CFG/bind.at" || echo 未记录)"
echo "boot_release=$([ -f "$CFG/boot.state" ] && grep '^bind_released_at=' "$CFG/boot.state" 2>/dev/null || echo 未释放)"
BB=/data/adb/ksu/bin/busybox
[ -x "$BB" ] || BB=''
echo "bootanim_strings=$(${BB:+$BB }strings /system/bin/bootanimation 2>/dev/null | grep -oE '/[a-zA-Z0-9_./-]*bootanimation[^ ]*\.zip' | sort -u | tr '\n' ' ')"
echo "=== 判定 ==="
N=$(cat "$CFG/bind.count" 2>/dev/null || echo 0)
if [ "$N" -gt 0 ] 2>/dev/null; then
  echo "✔ 早期 bind 已覆盖 $N 个真实路径 —— 下次开机应显示自研动画"
  echo "  开机完成后 boot-completed.sh 会释放，避免亮屏/解锁误显示"
elif [ "$(getprop debug.sf.nobootanimation 2>/dev/null)" != "1" ]; then
  echo "⚠ 官方禁播开关未置 1：亮屏/解锁被拉起 bootanim 可能再播一次"
  echo "  处理：WebUI 点「立即收尾」，或 sh bin/release.sh（幂等，不重启）"
fi
if [ "$(getprop service.bootanim.exit 2>/dev/null)" = "0" ]; then
  echo "⚠ 退出标志仍为 0：可能被旧版 preview 残留或 ROM 属性触发器改写"
  echo "  处理：WebUI 点「立即收尾」，或 sh bin/release.sh（幂等，不重启）"
fi
if [ -f "$CFG/release.state" ]; then
  echo "✔ 统一收尾已执行（service.sh 跨 KSU/Magisk 通用，不依赖 boot-completed.sh）"
  echo "✔ 低频保险看门常驻（默认守护关闭时也运行，开机完成后巡检两个标志）"
  echo "✔ 重启生效链：sh bin/verifyboot.sh 可看 bound_ok 与完整判定"
fi
if [ -f "$CFG/boot.state" ] && grep -q '^bind_released_at=' "$CFG/boot.state" 2>/dev/null; then
  echo "✔ 开机后 bind 已按预期释放（防亮屏/解锁误显示），下次完整开机自动重挂"
else
  echo "✘ 早期 bind 未生效：post-fs-data 未执行（安全模式 / late-load）或探测不到路径"
  echo "  处理：WebUI 点「重新探测并绑定」，或完整重启一次；不要靠 service.sh 时机"
fi
if [ -f "$CFG/paths.state" ] && [ "$(wc -l < "$CFG/paths.state")" -gt 1 ] 2>/dev/null; then
  echo "提示：本机有多个候选路径，AOSP 按 /apex > /product > /oem > /system 顺序取第一个"
  echo "      只改 system/media 会被前面的抢先 —— 这正是「还是原来的动画」的常见原因"
fi
if [ -f "$MOD/system/media/bootanimation.zip" ]; then
  echo "systemless 覆盖：已就位（装了 Hybrid Mount 时也会走这条）"
else
  echo "systemless 覆盖：缺失 → 在 WebUI 点一次「设为开机动画」"
fi
if [ -f "$CFG/backup/bootanimation.zip" ]; then
  echo "原厂动画备份：已保存，可随时还原"
fi
echo "第一屏厂商 logo 属 splash 分区，不在替换范围"
sh "$MOD/bin/bootanim.sh" status 2>/dev/null
