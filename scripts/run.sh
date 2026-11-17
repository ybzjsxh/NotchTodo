#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
./scripts/build.sh mac
open build/mac/Build/Products/Debug/NotchTodo.app --args --demo
