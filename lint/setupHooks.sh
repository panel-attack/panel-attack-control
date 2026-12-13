#!/bin/sh
# Makes git check the names of new functions before each commit, and start each commit message from .gitmessage, in this
# clone and all its worktrees:
#   sh lint/setupHooks.sh
# A pre-commit hook of your own is kept, with the check added as its first step; running this again changes nothing.
cd "$(git rev-parse --show-toplevel)" || exit 1
hooksDirectory=$(git config core.hooksPath)
if [ -z "$hooksDirectory" ]; then
  hooksDirectory=$(git rev-parse --git-path hooks)
fi
hook="$hooksDirectory/pre-commit"
# a branch from before the check has no script, so its commits go on unchecked
step='script="$(git rev-parse --show-toplevel)/lint/checkFunctionNames.sh"; [ ! -f "$script" ] || sh "$script" || exit 1'

mkdir -p "$hooksDirectory"
if [ ! -f "$hook" ]; then
  printf '#!/bin/sh\n%s\n' "$step" > "$hook"
  echo "Made $hook, which checks the names of new functions"
elif grep -q "checkFunctionNames.sh" "$hook"; then
  echo "$hook already checks the names of new functions"
else
  # the step goes after the first line, which names the shell
  awk -v step="$step" 'NR == 1 { print; print step; next } { print }' "$hook" > "$hook.new" && mv "$hook.new" "$hook"
  echo "Added the function name check to the start of $hook"
fi
chmod +x "$hook"

# the template's notes start with ;, so the ## headings it keeps are not taken for comments
git config core.commentChar ";"
git config commit.template .gitmessage
echo "Commit messages start from .gitmessage, with ; marking the notes stripped at commit time"

if ! command -v luajit > /dev/null 2>&1 && ! command -v lua > /dev/null 2>&1; then
  echo "Install luajit or lua for the check to run; until then commits go on unchecked"
fi
