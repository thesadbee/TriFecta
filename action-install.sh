#!/usr/bin/env bash

set -eo pipefail

rime_version=1.17.0
rime_git_hash="33e7814"
sparkle_version=2.6.2

rime_archive="rime-${rime_git_hash}-macOS-universal.tar.bz2"
rime_download_url="https://github.com/rime/librime/releases/download/${rime_version}/${rime_archive}"

sparkle_archive="Sparkle-${sparkle_version}.tar.xz"
sparkle_download_url="https://github.com/sparkle-project/Sparkle/releases/download/${sparkle_version}/${sparkle_archive}"

mkdir -p download && (
    cd download
    [ -z "${no_download}" ] && curl -fsSLO --retry 3 "${rime_download_url}"
    tar --bzip2 -xf "${rime_archive}"
    [ -z "${no_download}" ] && curl -fsSLO --retry 3 "${sparkle_download_url}"
    tar -xJf "${sparkle_archive}"
)

# A fresh checkout has no gitlinks for librime or plum.
mkdir -p librime Frameworks
if [ ! -f librime/src/rime_api_stdbool.h ]; then
    curl -fsSL --retry 3 "https://github.com/rime/librime/archive/refs/tags/${rime_version}.tar.gz" |
        tar -xz -C librime --strip-components 1 "librime-${rime_version}/src" "librime-${rime_version}/include"
fi
if [ ! -f plum/rime-install ]; then
    mkdir -p plum
    curl -fsSL --retry 3 https://github.com/rime/plum/archive/b1be1969f914cc005add4090631b855db00c2591.tar.gz |
        tar -xz -C plum --strip-components 1
fi
cp -R download/dist librime/
cp -R download/Sparkle.framework Frameworks/
make copy-rime-binaries
cp plum/rime-install bin/

# The base schemas and OpenCC data are already tracked.
if [ -n "${SQUIRREL_BUNDLED_RECIPES}" ]; then
    rime_dir=plum/output bash plum/rime-install ${SQUIRREL_BUNDLED_RECIPES}
fi
