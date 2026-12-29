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
VER=${APP_VERSION:-v1.1.0}
OUT="$HERE/out"
WORK=$(mktemp -d "${TMPDIR:-/dev/shm}/auroraboot.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK"/{compiled,classes,dex,gen,module/presets} "$OUT"
export LD_LIBRARY_PATH="$BT/lib:${LD_LIBRARY_PATH:-}"

echo "[1/6] 生成三套开机动画帧"
python3 "$HERE/tools/gen_frames.py" "$OUT"
cp -r "$HERE/module/." "$WORK/module/"
# 三套预设共 50MB+，不复制进 tmpfs（CI runner /dev/shm 仅 64MB），改用硬链接单独打包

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

echo "[3/6] 打包模块 zip"
ZIP="$OUT/AuroraBootAnim-$VER-module.zip"  # 52MB，tmpfs 放不下，直接落工作区
(cd "$WORK/module" && zip -q -r -X -0 "$ZIP" . -x '.*' -x '__MACOSX/*' -x 'presets/*')
mkdir -p "$OUT/.pack/presets"
for p in aurora abyss minimal; do
  ln -sf "$OUT/bootanimation-$p.zip" "$OUT/.pack/presets/bootanimation-$p.zip"
done
(cd "$OUT/.pack" && zip -q -r -X -0 "$ZIP" presets)
rm -rf "$OUT/.pack"

echo "[4/6] 安全与格式门禁"
python3 "$HERE/check_safety.py" "$APK" "$ZIP" "$BT" "$OUT" "$HERE"

echo "[5/6] 生成预览视频与独立临时-root 脚本"
python3 "$HERE/tools/make_preview_video.py" "$OUT" "$VER"
cp "$HERE/tools/aurora-preview.sh" "$OUT/aurora-preview.sh"

echo "[6/6] 落盘"
cp "$APK" "$OUT/"
(cd "$OUT" && sha256sum AuroraBootAnim-$VER-preview.apk AuroraBootAnim-$VER-module.zip \
  AuroraBootAnim-$VER-preview.mp4 aurora-preview.sh \
  bootanimation-aurora.zip bootanimation-abyss.zip bootanimation-minimal.zip > SHA256SUMS.txt)
ls -l "$OUT"/AuroraBootAnim-$VER-preview.apk "$OUT"/AuroraBootAnim-$VER-module.zip \
  "$OUT"/AuroraBootAnim-$VER-preview.mp4 "$OUT"/bootanimation-*.zip
