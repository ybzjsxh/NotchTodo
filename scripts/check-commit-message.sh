#!/bin/sh
# Validate a single commit message against the Conventional Commits rules
# described in AGENTS.md. Used by .githooks/commit-msg and check-commits.sh.
#
# Usage: scripts/check-commit-message.sh <commit-message-file>

set -u

# Commit messages are ASCII in the subject; force ASCII collation so [a-z],
# [A-Z] and grep ranges behave as intended under a UTF-8 locale.
LC_ALL=C
export LC_ALL

msg_file=${1:-}
if [ ! -f "$msg_file" ]; then
  echo "usage: scripts/check-commit-message.sh <commit-message-file>" >&2
  exit 2
fi

# Drop comment lines and leading blank lines, keep the rest verbatim.
message=$(grep -v '^#' "$msg_file" | sed -e '/./,$!d')
subject=$(printf '%s\n' "$message" | sed -n '1p')

fail() {
  echo "提交信息不符合 Conventional Commits 规范：" >&2
  echo "  $subject" >&2
  echo "$1" >&2
  echo "" >&2
  echo "正确格式示例：" >&2
  echo "  feat(sync): add opt-in CloudKit sync with offline merge" >&2
  echo "  fix(notch): keep panel visible after display change" >&2
  echo "  chore: release NotchTodo v0.12.2" >&2
  echo "" >&2
  echo "规则见 AGENTS.md 的「提交信息」一节。" >&2
  exit 1
}

# Merge, plain revert and autosquash commits are exempt.
case "$subject" in
  "Merge "* | "Revert "* | "fixup! "* | "squash! "*)
    exit 0
    ;;
esac

if [ -z "$subject" ]; then
  fail "提交信息为空。"
fi

# <type>(<scope>)!?: <description>
if ! printf '%s\n' "$subject" | grep -Eq '^[a-z]+(\([a-z0-9._/-]+\))?!?: [^ ].*'; then
  fail "标题应为 <type>(<scope>): <description>，缺少类型前缀或冒号后的空格。"
fi

type=$(printf '%s' "$subject" | sed -E 's/^([a-z]+).*/\1/')
case "$type" in
  feat | fix | docs | style | refactor | perf | test | build | ci | chore | revert)
    ;;
  *)
    fail "类型 \"$type\" 不在允许列表中（feat fix docs style refactor perf test build ci chore revert）。"
    ;;
esac

length=$(printf '%s' "$subject" | awk '{ print length }')
if [ "$length" -gt 72 ]; then
  fail "标题长度 ${length} 字符，超过 72 字符上限。"
fi

case "$subject" in
  *.) fail "标题结尾不要加句号。" ;;
  *" ") fail "标题结尾不要留空格。" ;;
esac

description=${subject#*: }
case "$description" in
  [A-Z]*) fail "标题描述用小写开头。" ;;
esac

exit 0
