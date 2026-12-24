#!/usr/bin/env bash
#
# build-app.sh — 构建 TriFectaSettings.app
#
# 用法：bash scripts/build-app.sh [release|debug]   （默认 release）
# 产物：settings/dist/TriFectaSettings.app（ad-hoc 签名）
#
# 说明：
#  - 主构建走 SwiftPM（Command Line Tools 环境也可构建；xcodeproj 供 Xcode 用户）。
#  - 仓库可能位于 iCloud 同步目录（~Documents）：codesign 拒绝 fileprovider/provenance
#    等扩展属性，因此构建与签名全部在 /tmp 完成后才拷贝回 dist/。
#
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcodebuild -version >/dev/null 2>&1 && [ -d "/Applications/Xcode-beta.app/Contents/Developer" ] && [ -z "${DEVELOPER_DIR:-}" ]; then
  export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
fi

CONFIG="${1:-release}"
ROOT="$(pwd)"
SCRATCH="${SCT_SCRATCH:-/tmp/trifecta-settings-build-$(id -u)}"
WORK="$(mktemp -d /tmp/TriFectaSettings-build.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/TriFectaSettings.app"
PET_STAGE="$WORK/TriFectaPet.app"

mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
mkdir -p "$PET_STAGE/Contents/MacOS" "$PET_STAGE/Contents/Resources"

build_args=(-c "$CONFIG" --scratch-path "$SCRATCH")
if [ "${BUILD_UNIVERSAL:-}" = 1 ]; then
  build_args+=(--arch arm64 --arch x86_64)
fi
swift build "${build_args[@]}"
BIN_DIR="$(swift build "${build_args[@]}" --show-bin-path)"

# 1. 组装 TriFectaSettings.app
cp "$BIN_DIR/TriFectaSettings" "$STAGE/Contents/MacOS/TriFectaSettings"
cp "Sources/TriFectaSettings/Resources/Info.plist" "$STAGE/Contents/Info.plist"
cp "$ROOT/../resources/RimeIcon.icns" "$STAGE/Contents/Resources/AppIcon.icns"
if [ -f "$ROOT/../THIRD_PARTY_NOTICES.md" ]; then
  cp "$ROOT/../THIRD_PARTY_NOTICES.md" "$STAGE/Contents/Resources/THIRD_PARTY_NOTICES.md"
fi

# 2. 组装 TriFectaPet.app（内嵌精简版双皮肤素材 data/pet）
cp "$BIN_DIR/TriFectaPet" "$PET_STAGE/Contents/MacOS/TriFectaPet"
cp "Sources/TriFectaPet/Resources/Info.plist" "$PET_STAGE/Contents/Info.plist"
cp "$ROOT/../resources/RimeIcon.icns" "$PET_STAGE/Contents/Resources/AppIcon.icns"
if [ -d "$ROOT/../data/pet" ]; then
  ditto "$ROOT/../data/pet" "$PET_STAGE/Contents/Resources/pet"
fi
if [ -f "$ROOT/../THIRD_PARTY_NOTICES.md" ]; then
  cp "$ROOT/../THIRD_PARTY_NOTICES.md" "$PET_STAGE/Contents/Resources/THIRD_PARTY_NOTICES.md"
fi

# 在 /tmp 内完成签名（远离 iCloud 属性戳）
xattr -cr "$STAGE" "$PET_STAGE" 2>/dev/null || true
codesign --force -s - "$STAGE"
codesign --verify --deep "$STAGE"
codesign --force -s - "$PET_STAGE"
codesign --verify --deep "$PET_STAGE"

# 同步回 dist/
OUT="$ROOT/dist/TriFectaSettings.app"
PET_OUT="$ROOT/dist/TriFectaPet.app"
rm -rf "$OUT" "$PET_OUT"
mkdir -p "$(dirname "$OUT")"
cp -R "$STAGE" "$OUT"
cp -R "$PET_STAGE" "$PET_OUT"

echo "构建完成：$OUT"
echo "构建完成：$PET_OUT"
echo "版本：$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OUT/Contents/Info.plist")"
echo "签名：$(codesign -dv "$OUT" 2>&1 | grep -m1 'Authority\|Signature=' || echo 'ad-hoc')"
