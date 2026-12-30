#!/system/bin/sh
# 极光开机动画 · 重启生效链自检（v2.1.0）
# 回答一个具体问题：完整重启 / 硬重启后，开机动画到底有没有被换掉？
# 只读探测 + 自身状态文件，不挂载、不 setprop、不联网、不写系统分区。
set +e
MOD=${0%/bin/verifyboot.sh}
case "$MOD" in /data/adb/modules/*) ;; *) MOD=/data/adb/modules/aurora_bootanim ;; esac
CFG=/data/adb/aurora_bootanim
CONF=$CFG/bootanim.conf
[ -f "$CONF" ] || CONF=$MOD/config/bootanim.conf
getconf() { grep -E "^$1=" "$CONF" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d ' "\r'; }
sig() {
  [ -f "$1" ] || return 1
  o=$(cksum "$1" 2>/dev/null) || o=''
  if [ -n "$o" ]; then echo "$o" | cut -d' ' -f1-2 | tr ' ' ':'
  else stat -c 'size:%s' "$1" 2>/dev/null; fi
}
P=$(getconf PRESET)
case "$P" in aurora|abyss|minimal|nebula) ;; *) P=aurora ;; esac
ZIP="$MOD/system/media/bootanimation.zip"
[ -f "$ZIP" ] || ZIP="$MOD/presets/bootanimation-$P.zip"

echo "========== 重启生效链自检 =========="
echo "preset=$P"
echo "source=$ZIP"
echo "source_sig=$(sig "$ZIP" 2>/dev/null)"
echo "boot_completed=$(getprop sys.boot_completed 2>/dev/null)"
echo "nobootanimation=$(getprop debug.sf.nobootanimation 2>/dev/null)（开机后应为 1）"
echo "exit_flag=$(getprop service.bootanim.exit 2>/dev/null)"
echo "guard=$(getconf SOFTBOOT_GUARD)"
echo "early_state=$([ -f "$CFG/early.state" ] && cat "$CFG/early.state" || echo 未执行)"
echo "bind_at=$([ -f "$CFG/bind.at" ] && cat "$CFG/bind.at" || echo 未记录)"
echo "early_check=$([ -f "$CFG/early.check" ] && tr '\n' ' ' < "$CFG/early.check" || echo 无自检记录)"
echo "release_state=$([ -f "$CFG/release.state" ] && tr '\n' ' ' < "$CFG/release.state" || echo 未收尾)"
echo "restore_layers=$([ -f "$CFG/restore.bound" ] && wc -l < "$CFG/restore.bound" || echo 0)"

WANT=$(sig "$ZIP" 2>/dev/null)
ok=0; total=0
if [ -f "$CFG/paths.state" ]; then
  while read -r f; do
    [ -f "$f" ] || continue
    total=$((total+1))
    s=$(sig "$f" 2>/dev/null)
    if [ -n "$WANT" ] && [ "$s" = "$WANT" ]; then
      ok=$((ok+1)); echo "  [自研] $f  $s"
    else
      echo "  [原厂/其它] $f  $s"
    fi
  done < "$CFG/paths.state"
fi
echo "live_match=$ok/$total（开机后应为 0/$total，因为收尾已回填原厂）"
echo "-----------------------------------"
if [ ! -f "$CFG/early.state" ]; then
  echo "结论：post-fs-data 未执行（安全模式 / late-load / 模块被禁用）→ 本次开机不会换动画"
  echo "处理：退出安全模式、在管理器启用模块后完整重启"
elif grep -q 'bound_ok=0/' "$CFG/early.check" 2>/dev/null; then
  echo "结论：开机早期绑定失败（bound_ok=0），所以硬重启后仍是原厂动画"
  echo "处理：WebUI 点「立即收尾」后完整重启；仍失败请把本输出发我"
elif [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && [ "$ok" = "0" ] && \
     [ "$(getprop debug.sf.nobootanimation 2>/dev/null)" = "1" ]; then
  echo "结论：✔ 正常。开机时已播自研动画，收尾后已回填原厂并禁播，"
  echo "      亮屏/解锁不会再冒动画；下次完整重启会重新 bind 再播一次"
else
  echo "结论：状态介于开机与收尾之间，或 ROM 有私有 bootanimation 实现；"
  echo "      请结合 early_check 与 live_match 判断，必要时点「立即收尾」"
fi
echo "==================================="
