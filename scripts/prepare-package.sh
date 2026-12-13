#!/usr/bin/env bash
set -euo pipefail

app="$1/Build/Products/Release/Squirrel.app"
contents="$app/Contents"
mkdir -p package "$1/installer-scripts"
cp scripts/preinstall scripts/postinstall "$1/installer-scripts/"
ditto settings/dist/TriFectaSettings.app "$contents/MacOS/TriFectaSettings.app"
# Xcode 列出基础方案，额外的语言模型由 plum 在构建时下载。
if [ -d plum/output ]; then
    ditto plum/output "$contents/SharedSupport"
fi
codesign --force --sign - --entitlements resources/Squirrel.entitlements "$app"
