#!/bin/sh
# 极光开机动画 · 刷入前自检（电脑 / 手机终端均可跑）
# 用法: sh verify_module.sh <要刷的zip>
# 按 KernelSU 官方规范逐项检查，明确告诉你「这个能不能刷」。
Z="$1"
[ -n "$Z" ] || { echo "用法: sh verify_module.sh <zip路径>"; exit 2; }
[ -f "$Z" ] || { echo "❌ 文件不存在：$Z"; exit 2; }
echo "检查：$Z ($(wc -c < "$Z") bytes)"

FAIL=0
ck() { if [ "$1" = "0" ]; then echo "  ✓ $2"; else echo "  ❌ $2"; FAIL=1; fi }

# 1) 根目录精确名 module.prop —— ksud 按名提取，取不到就报 specified file not found in archive
unzip -Z1 "$Z" 2>/dev/null | grep -qx 'module.prop'
ck "$?" "根目录存在精确名 module.prop（KSU 第一道硬性检查）"

P=$(unzip -p "$Z" module.prop 2>/dev/null)
[ -n "$P" ]; ck "$?" "module.prop 可读取"
for k in id name version versionCode author description; do
  n=$(printf '%s\n' "$P" | grep -c "^$k=")
  [ "$n" = "1" ]; ck "$?" "module.prop 字段 $k 恰好出现一次"
done
printf '%s\n' "$P" | grep -Eq '^id=[a-zA-Z][a-zA-Z0-9._-]+$'
ck "$?" "id 符合 ^[a-zA-Z][a-zA-Z0-9._-]+$"
printf '%s\n' "$P" | grep -Eq '^versionCode=[0-9]+$'
ck "$?" "versionCode 为十进制整数"
CR=$(printf '%s\n' "$P" | tr -cd '\r' | wc -c)
[ "$CR" = "0" ]
ck "$?" "module.prop 为 LF 换行"

# 2) 路径与压缩方式
BAD=$(unzip -Z1 "$Z" 2>/dev/null | grep -E '^/|\.\.|\\' | head -3)
[ -z "$BAD" ]; ck "$?" "无绝对路径 / .. / 反斜杠"
unzip -Z -v "$Z" 2>/dev/null | grep -q 'Stored' || true
echo "  · 压缩方式："$(unzip -Z -v "$Z" 2>/dev/null | grep -oE 'Stored|Defl:N' | sort -u | tr '\n' ' ')

echo "  · 根目录条目："$(unzip -Z1 "$Z" 2>/dev/null | grep -v / | tr '\n' ' ')

if [ "$FAIL" = "0" ]; then
  echo "✅ 结论：这是合规 KernelSU 模块包 —— 在管理器里【不要解压】直接选这个 zip 刷入。"
else
  echo "❌ 结论：这不是合规模块包，刷入会报 Error: specified file not found in archive。"
  echo "   请改用单独发的 FLASH-THIS-AuroraBootAnim-*.zip；"
  echo "   NOT-A-MODULE-* 开头的是取文件用的，bootanimation-*.zip 是动画素材，都不能刷。"
fi
exit "$FAIL"
