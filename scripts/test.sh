#!/bin/zsh
set -euo pipefail
# Resolve the project root relative to this script.
cd -- "$(dirname -- "$0")/.."
test_dir=$(mktemp -d /tmp/notchtodo-tests.XXXXXX)
trap 'rm -rf "$test_dir"' EXIT
swiftc -module-cache-path "$test_dir/cache" -parse-as-library NotchTodo/Core/AppSettings.swift NotchTodo/Core/TodoItem.swift NotchTodo/Core/TodoStore.swift Tests/NotchTodoCoreTests/main.swift -o "$test_dir/core-tests"
"$test_dir/core-tests"
