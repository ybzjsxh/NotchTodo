#!/bin/zsh
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
test_dir=$(mktemp -d /tmp/notchtodo-preview-tests.XXXXXX)
trap 'rm -rf "$test_dir"' EXIT
app="$test_dir/PreviewTests.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -R NotchTodo/Resources/Renderer "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>PreviewTests</string><key>CFBundleIdentifier</key><string>local.notchtodo.preview-tests</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PLIST
swiftc -module-cache-path "$test_dir/cache" -parse-as-library NotchTodo/Core/AccentTheme.swift NotchTodo/Core/AccentPalette.swift NotchTodo/Core/AppLanguage.swift NotchTodo/Core/AppSettings.swift NotchTodo/Views/MarkdownPreview.swift Tests/MarkdownPreviewTests/main.swift -o "$app/Contents/MacOS/PreviewTests"
"$app/Contents/MacOS/PreviewTests"
