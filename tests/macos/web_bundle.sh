#!/bin/bash
# Exercise the release staging block without requiring Xcode on Linux CI.
set -eu
cd "$(dirname "$0")/../../macos"
grep -Fq 'TAILREMOTE_REQUIRE_WEB_BUNDLE=1 TAILREMOTE_UI_TEST=0 ./build.sh --release' release.sh
grep -Fq 'TAILREMOTE_REQUIRE_WEB_BUNDLE=1 TAILREMOTE_UI_TEST=1 ./macos/build.sh --release' ../.github/workflows/release.yml
app=$(mktemp -d)
trap 'rm -rf "$app"' EXIT
export app configuration=release ESBUILD_PATH=/usr/bin/false
mkdir -p "$app/Contents/Resources"
cp -R ../web "$app/Contents/Resources/Web"
sed -n '/^rsync .*web\//,/^    strip /p' build.sh | sed '1d;$d' > "$app/stage.sh"
echo fi >> "$app/stage.sh"
TAILREMOTE_REQUIRE_WEB_BUNDLE=0 bash -e "$app/stage.sh" 2>"$app/log"
grep -q 'warning:.*ESBUILD_PATH' "$app/log"
test -s "$app/Contents/Resources/Web/i18n.js"
if TAILREMOTE_REQUIRE_WEB_BUNDLE=1 bash -e "$app/stage.sh" 2>"$app/log"; then
    exit 1
fi
grep -q 'esbuild bundle failed' "$app/log"
