#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
# Refresh Config/Local.xcconfig from the uncommitted .env.
python3 scripts/local_config.py write --quiet
platform="${1:-mac}"
if [[ "$platform" == "ios" ]]; then
  xcodebuild -project NotchTodo.xcodeproj -scheme NotchTodo-iOS -configuration Debug -sdk iphonesimulator -derivedDataPath build/ios build
else
  xcodebuild -project NotchTodo.xcodeproj -scheme NotchTodo -configuration Debug -derivedDataPath build/mac CODE_SIGNING_ALLOWED=NO build
fi
