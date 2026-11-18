#!/bin/bash
# Readies a cloud session for Panel Attack: the LÖVE that cloud/loveHash.txt pins, a virtual display, and
# panelAttackControl on the PATH. Safe to run again; each part is skipped when it is already done.
#
# LÖVE comes from the love-<hash> release that .github/workflows/buildLove.yml builds: in $LOVE_RELEASE_REPO
# (owner/name) when set, otherwise in the repo this checkout was cloned from.
set -euo pipefail

CONTROL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# the last two parts of origin's URL, which is https://, git@ or the cloud's git proxy
REPO="${LOVE_RELEASE_REPO:-$(git -C "$CONTROL" remote get-url origin | sed -e 's#\.git$##' -e 's#.*[:/]\([^/:]*/[^/:]*\)$#\1#')}"
HASH="$(tr -d '[:space:]' < "$CONTROL/cloud/loveHash.txt")"
LOVE_ROOT=/opt/love
DISPLAY_NUMBER=99
SCREEN=1920x1080x24

SUDO=""
if [ "$(id -u)" != 0 ]; then
  SUDO=sudo
fi

install_love() {
  local target="$LOVE_ROOT/$HASH"
  if [ ! -x "$target/AppRun" ]; then
    local download
    download="$(mktemp -d)"
    echo "-- fetching LÖVE $HASH"
    # over REST: gh release download uses GraphQL, which the cloud session's GitHub proxy refuses
    local asset
    if ! asset="$(gh api "repos/$REPO/releases/tags/love-$HASH" \
        --jq '[.assets[] | select(.name | endswith(".AppImage")) | .id][0] // empty')" \
      || [ -z "$asset" ] \
      || ! gh api -H "Accept: application/octet-stream" "repos/$REPO/releases/assets/$asset" > "$download/love.AppImage"; then
      echo "Could not download release love-$HASH from $REPO; gh's error is above. If the release does not exist" >&2
      echo "yet, build it (about 15 minutes), then run this again:" >&2
      echo "  gh workflow run buildLove.yml -R $REPO -f hash=$HASH" >&2
      exit 1
    fi
    chmod +x "$download"/*.AppImage
    # extracted rather than mounted: a container has no FUSE
    (cd "$download" && ./*.AppImage --appimage-extract > /dev/null)
    $SUDO mkdir -p "$LOVE_ROOT"
    $SUDO rm -rf "$target"
    $SUDO mv "$download/squashfs-root" "$target"
    rm -rf "$download"
  fi
  $SUDO ln -sfn "$target/AppRun" /usr/local/bin/love
}

start_display() {
  if xdpyinfo -display ":$DISPLAY_NUMBER" > /dev/null 2>&1; then
    return
  fi
  # left by an Xvfb that died with an earlier container, it would make the new one refuse to start
  $SUDO rm -f "/tmp/.X$DISPLAY_NUMBER-lock" "/tmp/.X11-unix/X$DISPLAY_NUMBER"
  setsid nohup Xvfb ":$DISPLAY_NUMBER" -screen 0 "$SCREEN" -nolisten tcp > /tmp/xvfb.log 2>&1 &
  for _ in $(seq 50); do
    if xdpyinfo -display ":$DISPLAY_NUMBER" > /dev/null 2>&1; then
      return
    fi
    sleep 0.1
  done
  echo "Xvfb did not start; see /tmp/xvfb.log" >&2
  exit 1
}

# a cloud session's git identity is Claude's; the checkouts commit as the owner instead, with their GitHub noreply
# address, so nothing they push carries Claude as an author or committer
set_git_identity() {
  local owner
  if ! owner="$(gh api user --jq '[(.name // .login), "\(.id)+\(.login)@users.noreply.github.com"] | @tsv')"; then
    echo "-- could not read the owner from gh api user; commits keep this session's git identity" >&2
    return
  fi
  local name email checkout
  IFS=$'\t' read -r name email <<< "$owner"
  for checkout in "$(dirname "$CONTROL")"/*/; do
    if [ -d "$checkout/.git" ]; then
      git -C "$checkout" config user.name "$name"
      git -C "$checkout" config user.email "$email"
    fi
  done
}

install_love
start_display
set_git_identity
$SUDO ln -sfn "$CONTROL/panelAttackControl" /usr/local/bin/panelAttackControl

renderer="$(DISPLAY=":$DISPLAY_NUMBER" glxinfo -B 2>/dev/null | sed -n 's/^OpenGL renderer string: //p')"
echo "-- LÖVE $HASH, display :$DISPLAY_NUMBER ($renderer), panelAttackControl from $CONTROL"
if [ "${DISPLAY:-}" != ":$DISPLAY_NUMBER" ]; then
  echo "-- run game commands with DISPLAY=:$DISPLAY_NUMBER ALSOFT_DRIVERS=null; LÖVE needs a display even windowless"
fi
