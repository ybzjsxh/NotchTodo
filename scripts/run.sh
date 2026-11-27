#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
./scripts/build.sh mac
# Pass control to the requested build so NotchTodo can coordinate with any running version.
open -n build/mac/Build/Products/Debug/NotchTodo.app --args --demo
