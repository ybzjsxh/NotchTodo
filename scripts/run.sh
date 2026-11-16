#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
./scripts/build.sh mac
open build/mac/Build/Products/Debug/NotchTodo.app --args --demo
