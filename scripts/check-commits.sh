#!/bin/sh
# Audit commit messages in a revision range against the Conventional Commits
# rules in AGENTS.md.
#
# Usage: scripts/check-commits.sh [<range>]
#   default range: <first-commit>..HEAD, i.e. every commit in history.

set -u

root=$(git rev-parse --show-toplevel) || exit 1
cd "$root" || exit 1

range=${1:-$(git rev-list --max-parents=0 HEAD | tail -1)..HEAD}
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

failures=0
total=0
for sha in $(git rev-list --no-merges "$range"); do
  total=$((total + 1))
  git log -1 --format=%B "$sha" >"$tmp/msg"
  if ! scripts/check-commit-message.sh "$tmp/msg" >"$tmp/out" 2>&1; then
    failures=$((failures + 1))
    echo "✗ $(git log -1 --format='%h %s' "$sha")"
    sed -n '2,3p' "$tmp/out" | sed 's/^/  /'
  fi
done

if [ "$failures" -eq 0 ]; then
  echo "✓ ${total} 个提交全部符合 Conventional Commits 规范（${range}）"
  exit 0
fi

echo ""
echo "${failures} / ${total} 个提交不符合规范（${range}）"
exit 1
