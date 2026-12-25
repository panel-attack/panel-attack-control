#!/bin/sh
# Refuses a commit that adds code breaking the rules lint/ checks, such as function names. Run by the pre-commit hook
# lint/setupHooks.sh installs; a commit made with --no-verify skips it.
cd "$(git rev-parse --show-toplevel)" || exit 0
lint=lint/lintChanges.lua
. lint/findLua.sh
if [ -z "$interpreter" ]; then
  echo "lint: neither luajit nor lua is installed; run sh lint/setupHooks.sh to see how to install one, or commit with --no-verify" >&2
  exit 1
fi
git diff --cached -U0 -M --diff-filter=AMR -- '*.lua' ':(exclude,attr:linguist-vendored)' \
  ':(exclude,attr:linguist-generated)' | "$interpreter" "$lint"
