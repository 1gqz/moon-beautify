#!/bin/bash
# 打包月华美化。
# 用法：tools/package.sh <版本> [输出 zip]
# 版本可带 v 前缀。只改临时副本里的 _meta.lua，仓库源码不动。
# 压缩包根目录是 moon-beautify.koplugin，更新器按这个路径认 _meta.lua。
# 附件名必须是 moon-beautify-X.Y.Z.zip，否则月读检查更新认不出来。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?需要版本号，例如 0.1.5 或 v0.1.5}"
VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "版本号必须是 X.Y.Z，实际是 ${VERSION}" >&2
    exit 1
fi

OUT="${2:-dist/moon-beautify-${VERSION}.zip}"
mkdir -p "$(dirname "$OUT")"
OUT="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
rm -f "$OUT"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R moon-beautify.koplugin "$STAGE/moon-beautify.koplugin"
find "$STAGE" -name '.DS_Store' -delete

META="$STAGE/moon-beautify.koplugin/_meta.lua"
sed -i.bak -E "s/^([[:space:]]*version = \")[^\"]*(\")/\\1${VERSION}\\2/" "$META"
rm -f "${META}.bak"
grep -q "version = \"${VERSION}\"" "$META"

(cd "$STAGE" && zip -rqX "$OUT" moon-beautify.koplugin -x '*.DS_Store' '*~')
unzip -l "$OUT" | grep -q 'moon-beautify.koplugin/_meta.lua'
unzip -p "$OUT" moon-beautify.koplugin/_meta.lua | grep -q "version = \"${VERSION}\""
echo "$OUT"
