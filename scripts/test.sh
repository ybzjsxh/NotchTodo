#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
test_dir=$(mktemp -d /tmp/notchtodo-tests.XXXXXX)
trap 'rm -rf "$test_dir"' EXIT
app="$test_dir/CoreTests.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -R NotchTodo/Resources/*.lproj "$app/Contents/Resources/"
swiftc -module-cache-path "$test_dir/cache" -parse-as-library NotchTodo/Core/*.swift Tests/NotchTodoCoreTests/main.swift -o "$app/Contents/MacOS/CoreTests"
"$app/Contents/MacOS/CoreTests"
