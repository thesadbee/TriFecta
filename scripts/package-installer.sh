#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd -P)"
app="$(cd "$1" && pwd -P)"
output="$2"
[ "$(/usr/bin/basename "$app")" = Squirrel.app ]
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" = im.rime.inputmethod.Squirrel ]
/usr/bin/codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/trifecta-package.XXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT
/bin/mkdir "$stage/scripts"
/bin/cp "$repo/scripts/preinstall" "$repo/scripts/postinstall" "$stage/scripts/"

# Package the final signed bundle, after all resource changes and signing.
/usr/bin/tar --uid 0 --gid 0 -cpf "$stage/scripts/Squirrel.tar" -C "$(/usr/bin/dirname "$app")" Squirrel.app
digest="$(/usr/bin/shasum -a 256 "$stage/scripts/Squirrel.tar")"
printf '%s\n' "${digest%% *}" > "$stage/scripts/Squirrel.tar.sha256"
/bin/mkdir -p "$(/usr/bin/dirname "$output")"
# Keep PackageKit from replacing the live bundle before postinstall can synchronize it.
/usr/bin/pkgbuild --nopayload --identifier im.rime.inputmethod.Squirrel --version "$version" \
    --scripts "$stage/scripts" "$output"
