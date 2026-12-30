#!/system/bin/sh
# 极光开机动画 · KernelSU「执行 / Action」按钮入口
# 管理器点模块卡片上的 ▶执行 时，在 root shell 中运行本脚本，输出显示在管理器里。
#
# 功能：默认轮换到下一套预设并立即预览 5 秒（自定义切换哪个动画的最快入口）。
#       想固定执行某个动作，改 /data/adb/aurora_bootanim/action.conf 的 ACTION=：
#         cycle     轮换并预览（默认）
#         apply:xxx 设为开机动画并重启生效
#         preview:xxx[:秒]
#         softboot:xxx  软重启并显示动画
#         status    只看状态
#         diag      一键诊断（同 WebUI）
#         bind      重新探测并 bind 真实路径
#         unbind    解除 bind（还原原厂）
#       WebUI 里可以直接点按钮写这个配置，也可以直接执行对应命令。
#
# 安全边界：预设白名单、路径固定、只写模块自身配置与调试属性；
#   不联网、不改 SELinux/温控、不刷 boot/splash、不装二进制。
set +e
MOD=/data/adb/modules/aurora_bootanim
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
ACONF=$CFG/action.conf
B=$MOD/bin/bootanim.sh

[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
get() { grep -E '^PRESET=' "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
valid() { case "$1" in aurora|abyss|minimal|nebula) return 0 ;; *) return 1 ;; esac; }
next() { case "$(get)" in aurora) echo abyss ;; abyss) echo minimal ;; minimal) echo nebula ;; *) echo aurora ;; esac; }

ACT=$(grep -E '^ACTION=' "$ACONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r')
[ -n "$ACT" ] || ACT=cycle
CMD=${ACT%%:*}; ARG=${ACT#*:}; [ "$ARG" = "$ACT" ] && ARG=''

echo "=========================================="
echo " 极光开机动画 AuroraBootAnim v2.1.0"
echo " 执行动作：$ACT"
echo "=========================================="
case "$CMD" in
  cycle)
    P=$(next)
    echo "当前：$(get)  →  切换为：$P"
    sh "$B" apply "$P"
    echo
    echo "立即预览 5 秒（临时 root / 软重启通道，不改系统分区）…"
    sh "$MOD/bin/preview.sh" "$P" 5
    echo
    echo "提示：在 WebUI（< > 打开）里可以任选一套设为开机动画 / 预览 / 软重启播放。"
    echo "      ACTION= 配置见 $ACONF"
    ;;
  apply)
    if valid "$ARG"; then sh "$B" apply "$ARG"; else echo "未知预设：$ARG（aurora/abyss/minimal/nebula）"; fi ;;
  preview)
    P=${ARG%%:*}; S=${ARG#*:}; [ "$S" = "$P" ] && S=5
    case "$S" in ''|*[!0-9]*) S=5 ;; esac
    if valid "$P"; then sh "$MOD/bin/preview.sh" "$P" "$S"; else echo "未知预设：$P"; fi ;;
  softboot)
    P=$ARG; valid "$P" || P=$(get)
    sh "$MOD/bin/softboot.sh" "$P" ;;
  diag)
    sh "$MOD/bin/diag.sh" ;;
  bind)
    sh "$MOD/bin/mount.sh" probe; sh "$MOD/bin/mount.sh" remount; sh "$MOD/bin/mount.sh" status ;;
  unbind)
    sh "$MOD/bin/mount.sh" unbind; echo "已解除，重启或再执行 ▶执行=bind 可恢复" ;;
  status)
    sh "$B" status; sh "$MOD/bin/preview.sh" --status ;;
  *)
    echo "未知动作：$ACT（cycle / apply:xxx / preview:xxx / softboot:xxx / status / diag / bind / unbind）" ;;
esac
echo "------------------------------------------"
