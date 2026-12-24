#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
# Refresh Config/Local.xcconfig from the uncommitted .env.
python3 scripts/local_config.py write --quiet
platform="${1:-mac}"
if [[ "$platform" == "ios" ]]; then
  mkdir -p build
  # Serialize builds sharing build/ios so concurrent xcodebuild runs don't lock build.db.
  exec 9>build/ios-build.lock
  if ! python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)' 2>/dev/null; then
    echo "Another iOS build is already using build/ios; waiting for it to finish…"
    python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'
  fi
  xcodebuild -project NotchTodo.xcodeproj -scheme NotchTodo-iOS -configuration Debug -sdk iphonesimulator -derivedDataPath build/ios build
else
  xcodebuild -project NotchTodo.xcodeproj -scheme NotchTodo -configuration Debug -derivedDataPath build/mac CODE_SIGNING_ALLOWED=NO build
fi
