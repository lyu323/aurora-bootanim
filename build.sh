#!/usr/bin/env bash
# 极光开机动画：一键生成 3 套 bootanimation.zip + 模块 zip + 预览 APK。
# 纯 Python(PIL/numpy) 逐帧确定性绘制 + 纯 framework Java + 纯 shell 模块，无外部素材。
# 中间产物放 tmpfs：apksigner 的并行分块读取在某些 overlayfs 工作区会报 I/O error。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-/data/workspace/v44/sdk}}
BT=$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)
AJ="$SDK/platforms/android-34/android.jar"
[[ -x "$BT/aapt2" && -f "$AJ" ]] || { echo "缺少 build-tools / android-34"; exit 1; }
VER=${APP_VERSION:-v2.0.0}
OUT="$HERE/out"
WORK=$(mktemp -d "${TMPDIR:-/dev/shm}/auroraboot.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK"/{compiled,classes,dex,gen,module/presets} "$OUT"
export LD_LIBRARY_PATH="$BT/lib:${LD_LIBRARY_PATH:-}"

# 门禁前生成 update.json，保证版本一致
# update.json：管理器读 module.prop 的 updateJson 后显示「更新」按钮
python3 - "$HERE" "$OUT" "$VER" <<'PY'
import json, re, sys, os
here, out, ver = sys.argv[1], sys.argv[2], sys.argv[3]
prop = open(os.path.join(here,'module/module.prop'), encoding='utf-8').read()
vc = int(re.search(r'^versionCode=([0-9]+)$', prop, re.M).group(1))
u = {"version": ver, "versionCode": vc,
     "zipUrl": "https://github.com/lyu323/aurora-bootanim/releases/download/%s/FLASH-THIS-AuroraBootAnim-%s.zip" % (ver, ver),
     "changelog": "https://raw.githubusercontent.com/lyu323/aurora-bootanim/main/RELEASE_NOTES.md"}
s = json.dumps(u, ensure_ascii=False, indent=2) + '\n'
for d in (out, here):
    open(os.path.join(d, 'update.json'), 'w', encoding='utf-8').write(s)
print('update.json ->', u['versionCode'], u['zipUrl'])
PY
echo "[1/6] 生成四套开机动画帧 + 按钮图标"
python3 "$HERE/tools/gen_frames.py" "$OUT"
python3 "$HERE/tools/gen_icons.py" "$HERE/module/icons"
cp -r "$HERE/module/." "$WORK/module/"
# 四套预设共 50MB+，不复制进 tmpfs（CI runner /dev/shm 仅 64MB），改用硬链接单独打包

echo "[2/6] 编译预览 APK"
"$BT/aapt2" compile --dir "$HERE/src/res" -o "$WORK/compiled/res.zip"
"$BT/aapt2" link -o "$WORK/base.apk" -I "$AJ" \
  --manifest "$HERE/src/AndroidManifest.xml" --java "$WORK/gen" \
  --min-sdk-version 28 --target-sdk-version 35 --auto-add-overlay \
  -R "$WORK/compiled/res.zip"
find "$HERE/src" -name '*.java' > "$WORK/sources.txt"
find "$WORK/gen" -name '*.java' >> "$WORK/sources.txt"
javac --release 11 -cp "$AJ" -d "$WORK/classes" @"$WORK/sources.txt" 2>&1 | grep -v '^Note:' || true
"$BT/d8" --lib "$AJ" --min-api 28 --output "$WORK/dex" $(find "$WORK/classes" -name '*.class')
cp "$WORK/dex/classes.dex" "$WORK/classes.dex"
python3 - <<PY
import zipfile, shutil
p = "$WORK/base.apk"
with zipfile.ZipFile(p,'r') as zin, zipfile.ZipFile(p+'.tmp','w',zipfile.ZIP_DEFLATED) as zout:
    for i in zin.infolist(): zout.writestr(i, zin.read(i.filename))
    zout.write("$WORK/classes.dex",'classes.dex')
shutil.move(p+'.tmp',p)
PY
"$BT/zipalign" -f -p 4 "$WORK/base.apk" "$WORK/aligned.apk"
APK="$WORK/AuroraBootAnim-$VER-preview.apk"
"$BT/apksigner" sign --ks "$HERE/signing/auroraboot.jks" \
  --ks-key-alias auroraboot --ks-pass pass:auroraboot123 --key-pass pass:auroraboot123 \
  --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
  --out "$APK" "$WORK/aligned.apk"
"$BT/apksigner" verify --verbose --print-certs "$APK" | grep -E 'Verifies|Verified using v3 |SHA-256 digest'

echo "[3/6] 按 KernelSU 官方规范精确打包模块 zip"
python3 "$HERE/tools/pack_module.py" "$OUT" "$VER"
ZIP="$OUT/AuroraBootAnim-$VER-module.zip"

echo "[4/6] 安全与格式门禁"
python3 "$HERE/check_safety.py" "$APK" "$ZIP" "$BT" "$OUT" "$HERE"

echo "[5/6] 生成预览视频与独立临时-root 脚本"
python3 "$HERE/tools/make_preview_video.py" "$OUT" "$VER"
cp "$HERE/tools/aurora-preview.sh" "$OUT/aurora-preview.sh"
cp "$HERE/tools/verify_module.sh" "$OUT/verify_module.sh"

echo "[6/6] 更新检查入口 + 防呆化交付命名 + 落盘"
cp "$APK" "$OUT/"
# 唯一可刷包：名字直接写死 FLASH-THIS；其余 zip 一律 NOT-A-MODULE 前缀
FLASH="$OUT/FLASH-THIS-AuroraBootAnim-$VER.zip"
cp "$ZIP" "$FLASH"
# Magisk/APatch 兼容包单独发（不塞进全集包，避免全集包超 100MB 进不了 raw 备用通道）
cp "$OUT/AuroraBootAnim-$VER-module-magisk.zip" "$OUT/MAGISK-ONLY-AuroraBootAnim-$VER.zip"
for p in aurora abyss minimal nebula; do
  cp "$OUT/bootanimation-$p.zip" "$OUT/NOT-A-MODULE-bootanimation-$p.zip"
done
# 全集包（明确不可刷）+ 根目录醒目说明
BUNDLE="$OUT/NOT-A-MODULE-AuroraBootAnim-$VER-bundle.zip"
PACK="$OUT/.bundle"; rm -rf "$PACK"; mkdir -p "$PACK"
cp "$OUT/AuroraBootAnim-$VER-preview.mp4" "$OUT/AuroraBootAnim-$VER-preview.apk" \
   "$OUT/aurora-preview.sh" "$OUT/verify_module.sh" "$OUT/update.json" \
   "$OUT/NOT-A-MODULE-bootanimation-aurora.zip" "$OUT/NOT-A-MODULE-bootanimation-abyss.zip" \
   "$OUT/NOT-A-MODULE-bootanimation-minimal.zip" "$OUT/NOT-A-MODULE-bootanimation-nebula.zip" \
   "$PACK/"
printf '%s\n' 'Magisk / APatch 兼容包不在此全集包内（避免体积超过仓库 100MB 单文件限制）。' \
  '请在 Release 单独下载 MAGISK-ONLY-AuroraBootAnim-*.zip；' \
  'KernelSU 管理器只刷 FLASH-THIS-AuroraBootAnim-*.zip。' > "$PACK/000-Magisk兼容包单独下载.txt"
cp "$HERE/module/HOW_TO_FLASH.txt" "$PACK/000-先读我-DO-NOT-FLASH.txt"
printf '%s\n' '本压缩包是「取文件用的全集包」，根目录没有 module.prop，' \
  '刷入 KernelSU 必然报 Error: specified file not found in archive。' \
  '唯一可刷的是单独发的 FLASH-THIS-AuroraBootAnim-*.zip，且不要解压。' > "$PACK/000-请勿刷此包.txt"
(cd "$OUT" && sha256sum "FLASH-THIS-AuroraBootAnim-$VER.zip" \
  "AuroraBootAnim-$VER-preview.mp4" "AuroraBootAnim-$VER-preview.apk" \
  aurora-preview.sh verify_module.sh update.json "MAGISK-ONLY-AuroraBootAnim-$VER.zip" > SHA256SUMS.txt)
cp "$OUT/SHA256SUMS.txt" "$PACK/"
(cd "$PACK" && zip -q -r -X -0 "$BUNDLE" .)
rm -rf "$PACK"
# bundle 自身校验值追加（不含自身，避免循环）
(cd "$OUT" && sha256sum "NOT-A-MODULE-AuroraBootAnim-$VER-bundle.zip" >> SHA256SUMS.txt)
ls -l "$FLASH" "$BUNDLE" "$OUT/AuroraBootAnim-$VER-preview.mp4"
