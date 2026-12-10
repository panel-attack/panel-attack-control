#!/bin/bash
# Publishes a cloud/<topic> branch of the game repo the session works in (a private copy of the public one) to
# the user's public fork as review/<topic>, rebased onto the public repo's default branch so it carries none of
# the working repo's own commits. Prints a link that opens the public pull request form filled in from the commit
# message; the user opens the pull request.
#
#   publish.sh cloud/<topic>         fetch, rebase, test, push
#   publish.sh --push cloud/<topic>  after resolving a rebase conflict: test and push what review/<topic> holds
#
# It works only in a session that has the fork attached: the checkouts beside this one must include exactly one
# GitHub fork (whose parent is the public repo) and one other game checkout (the working repo). It pushes only
# review/<topic> to the fork's origin, and nothing anywhere else.
set -euo pipefail

die() {
  echo "publish: $*" >&2
  exit 1
}

mode=publish
if [ "${1:-}" = --push ]; then
  mode=push
  shift
fi
branch="${1:-}"
[[ "$branch" == cloud/?* ]] || die "usage: publish.sh [--push] cloud/<topic>"
review="review/${branch#cloud/}"

CONTROL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo_of() {
  git -C "$1" remote get-url origin | sed -e 's#\.git$##' -e 's#.*[:/]\([^/:]*/[^/:]*\)$#\1#'
}

fork_dir="" working_dir="" upstream=""
for dir in "$(dirname "$CONTROL")"/*/; do
  dir="${dir%/}"
  [ -d "$dir/.git" ] && [ "$dir" != "$CONTROL" ] || continue
  read -r is_fork parent < <(gh api "repos/$(repo_of "$dir")" --jq '[.fork, (.parent.full_name // "-")] | @tsv')
  if [ "$is_fork" = true ]; then
    [ -z "$fork_dir" ] || die "more than one fork is attached: $fork_dir and $dir"
    fork_dir="$dir" upstream="$parent"
  else
    [ -z "$working_dir" ] || die "more than one working game checkout: $working_dir and $dir"
    working_dir="$dir"
  fi
done
[ -n "$fork_dir" ] || die "this session has no public fork attached; publishing runs only in a session that has one"
[ -n "$working_dir" ] || die "this session has no working game checkout"
fork_repo="$(repo_of "$fork_dir")"
working_repo="$(repo_of "$working_dir")"
# the public repo is outside the session's GitHub API access, so its default branch comes from git, which reads it
upstream_base="$(git ls-remote --symref "https://github.com/$upstream" HEAD | sed -n 's#^ref: refs/heads/\(.*\)\tHEAD$#\1#p')"
[ -n "$upstream_base" ] || die "could not read the default branch of $upstream"
working_base="$(gh api "repos/$working_repo" --jq .default_branch)"

cd "$fork_dir"
git_path() {
  git rev-parse --git-path "$1"
}
if [ -d "$(git_path rebase-merge)" ] || [ -d "$(git_path rebase-apply)" ]; then
  die "a rebase is in progress in $fork_dir; finish it (git rebase --continue) and run publish.sh --push $branch"
fi
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "$fork_dir has uncommitted changes"

# nothing that names Claude goes public: not as an author or committer, nor in a trailer
refuse_claude() {
  if git log --format='%h %an <%ae> / %cn <%ce> %(trailers:unfold,separator=%x20)' "$1" \
      | grep -i 'claude\|anthropic' >&2; then
    die "the commits above name Claude; commit them as the user and publish again"
  fi
}

if [ "$mode" = publish ]; then
  echo "-- $working_repo $branch onto $upstream $upstream_base"
  git -C "$working_dir" fetch -q origin "+refs/heads/$branch:refs/remotes/origin/$branch" \
    "+refs/heads/$working_base:refs/remotes/origin/$working_base"
  git fetch -q "$working_dir" "+refs/remotes/origin/$branch:refs/publish/working-branch" \
    "+refs/remotes/origin/$working_base:refs/publish/working-base"
  git fetch -q "https://github.com/$upstream" "+refs/heads/$upstream_base:refs/publish/upstream-base"
  refuse_claude refs/publish/working-base..refs/publish/working-branch
  # the rebase rewrites every committer, so it commits as the branch's author rather than the session's identity
  git config user.name "$(git log -1 --format=%an refs/publish/working-branch)"
  git config user.email "$(git log -1 --format=%ae refs/publish/working-branch)"
  git checkout -q -B "$review" refs/publish/working-branch
  if ! git rebase -q --onto refs/publish/upstream-base refs/publish/working-base; then
    echo >&2
    echo "publish: the rebase onto $upstream $upstream_base stopped on a conflict in $fork_dir. Resolve it there," >&2
    echo "git add the files and git rebase --continue, then run: bash $CONTROL/cloud/publish.sh --push $branch" >&2
    exit 3
  fi
else
  [ "$(git symbolic-ref --short -q HEAD)" = "$review" ] || die "$fork_dir is not on $review; run publish.sh $branch first"
fi

commits="$(git rev-list --count refs/publish/upstream-base..HEAD)"
[ "$commits" -gt 0 ] || die "$review has nothing on top of $upstream $upstream_base"
echo "-- $review holds $commits commit(s) on top of $upstream $upstream_base:"
git log --oneline refs/publish/upstream-base..HEAD

refuse_claude refs/publish/upstream-base..HEAD

panelAttackControl --window=none test || die "the tests failed on $review; nothing was pushed"
panelAttackControl diagnostics || die "diagnostics found problems on $review; nothing was pushed"

# the lease is checked against the fork's current review branch, so a push there by anyone else is not overwritten
# silently: it is fetched first, and only a change between that fetch and this push makes the push fail
git fetch -q origin "+refs/heads/$review:refs/remotes/origin/$review" 2> /dev/null || true
git push -q --force-with-lease origin "HEAD:refs/heads/$review"

oldest="$(git rev-list --reverse refs/publish/upstream-base..HEAD | head -1)"
link="$(git log -1 --format=%B "$oldest" | python3 -c '
import sys, urllib.parse
upstream, base, fork_owner, review = sys.argv[1:]
title, _, body = sys.stdin.read().partition("\n")
query = urllib.parse.urlencode({"quick_pull": 1, "title": title.strip(), "body": body.strip()},
                               quote_via=urllib.parse.quote)
print("https://github.com/%s/compare/%s...%s:%s?%s" % (upstream, base, fork_owner, review, query))
' "$upstream" "$upstream_base" "${fork_repo%%/*}" "$review")"

echo "-- pushed $review to $fork_repo"
if [ "$commits" -gt 1 ]; then
  echo "-- the link fills the pull request from the oldest of the $commits commits; edit it if the others matter"
fi
echo "-- open the pull request: $link"
