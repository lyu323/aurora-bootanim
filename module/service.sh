#!/system/bin/sh
# 极光开机动画 · 开机阶段兜底 + 软重启守护（KernelSU late_start service）
#
# 为什么需要它：
#  1) KSU 3.x 的 system/ 挂载依赖 metamodule；没装 metamodule 或 /system/media 是软链时，
#     systemless 覆盖不生效，开机仍是原厂动画。KSU 官方明确「模块脚本无需 metamodule 即可工作」，
#     所以这里改用 AOSP 调试属性 debug.bootanimation.path 指向模块内预设 zip，开机即生效。
#  2) 软重启（ctl.restart zygote）不重走开机流程，bootanim 服务不会被自动拉起；
#     守护每 3 秒读一次 init.svc.zygote，检测到 zygote 从非 running 恢复为 running
#     （即一次软重启完成）后，手动 setprop ctl.start bootanim 播放一次自研动画。
#
# 开关：/data/adb/aurora_bootanim/bootanim.conf 的 SOFTBOOT_GUARD=1（默认开）、=0 关闭守护；
#       仅设置开机兜底属性，不做常驻。
# 安全边界：只读属性、只写三个调试属性与自身配置；不联网、不改 SELinux/温控、
#   不刷 boot/splash、不装二进制、不 remount。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf

getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal) ;; *) P=aurora ;; esac
ZIP="$MOD/presets/bootanimation-$P.zip"
[ -f "$ZIP" ] || exit 0

# 开机兜底：即使 systemless 没挂上，BootAnimation 也从这里读自定义包
setprop debug.bootanimation.path "$ZIP" 2>/dev/null

G=$(getconf SOFTBOOT_GUARD)
[ "$G" = "0" ] && exit 0

# 轻量守护：每 3 秒一次 getprop，无循环内的磁盘/网络/进程创建风暴
last=$(getprop init.svc.zygote 2>/dev/null)
while :; do
  sleep 3
  cur=$(getprop init.svc.zygote 2>/dev/null)
  if [ "$cur" = "running" ] && [ -n "$last" ] && [ "$last" != "running" ]; then
    sleep 2
    setprop debug.bootanimation.path "$ZIP" 2>/dev/null
    setprop ctl.start bootanim 2>/dev/null
  fi
  last="$cur"
done
