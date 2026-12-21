#!/bin/sh
# 下载 Anime4K GLSL 着色器（bloc97/Anime4K v4.0.1，MIT）到 dou-yixia/Anime4K/
# 只取效率/画质两条链用到的 8 个文件 + 上游 LICENSE（MIT 要求随附版权声明）。
# 着色器不进 git（照 VLCKit/MPVKit 的 fetch 方式），CI 编译前跑本脚本；本地缺文件时
# 播放侧会跳过 glsl-shaders（只记日志），不会崩。
set -e
cd "$(dirname "$0")/.."
DEST=dou-yixia/Anime4K
mkdir -p "$DEST"
FILES="Anime4K_Clamp_Highlights.glsl Anime4K_Restore_CNN_M.glsl Anime4K_Restore_CNN_VL.glsl Anime4K_Upscale_CNN_x2_S.glsl Anime4K_Upscale_CNN_x2_M.glsl Anime4K_Upscale_CNN_x2_VL.glsl Anime4K_AutoDownscalePre_x2.glsl Anime4K_AutoDownscalePre_x4.glsl"
missing=0
for f in $FILES; do [ -f "$DEST/$f" ] || missing=1; done
[ -f "$DEST/LICENSE.txt" ] || missing=1
if [ "$missing" = 0 ]; then echo "已存在 Anime4K 着色器"; exit 0; fi
URL=https://codeload.github.com/bloc97/Anime4K/tar.gz/refs/tags/v4.0.1
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
if ! curl -4 -L --fail --connect-timeout 20 --retry 3 --retry-all-errors -o "$TMP/anime4k.tar.gz" "$URL"; then
  echo "GitHub 直连失败，改用镜像下载…"
  curl -4 -L --fail --connect-timeout 20 --retry 3 --retry-all-errors -o "$TMP/anime4k.tar.gz" "https://ghproxy.net/$URL"
fi
tar -xzf "$TMP/anime4k.tar.gz" -C "$TMP"
for f in $FILES; do
  src=$(find "$TMP" -name "$f" -type f | head -1)
  [ -n "$src" ] || { echo "::error::上游 v4.0.1 里找不到 $f"; exit 1; }
  cp "$src" "$DEST/$f"
done
lic=$(find "$TMP" -maxdepth 2 -name "LICENSE*" -type f | head -1)
[ -n "$lic" ] || { echo "::error::上游 v4.0.1 里找不到 LICENSE"; exit 1; }
cp "$lic" "$DEST/LICENSE.txt"
echo "✅ Anime4K 着色器就绪（MIT，bloc97/Anime4K v4.0.1）"
