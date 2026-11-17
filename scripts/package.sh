#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
./scripts/build.sh mac
release_version=$(python3 scripts/version.py show)
release_build=$(python3 scripts/version.py show --build)
app_path="build/mac/Build/Products/Debug/NotchTodo.app"
plist_path="$app_path/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist_path")" == "$release_version" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$plist_path")" == "$release_build" ]]
mkdir -p build/demo
archive_path="build/demo/NotchTodo-${release_version}-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$app_path" "$archive_path"
cp "$archive_path" build/demo/NotchTodo-demo.zip
printf 'Packaged %s (build %s)\n' "$archive_path" "$release_build"
