#!/bin/bash
# The setup script of the Claude cloud environment for Panel Attack: paste this whole file into the
# environment's Setup script box. It installs what does not change from session to session - a virtual
# display with software OpenGL, ffmpeg, Lua and lua-language-server - and Claude's instructions, so the
# environment cache keeps all of it. LÖVE itself is fetched by cloud/bootstrap.sh at the hash
# cloud/loveHash.txt pins, which changes without touching this script and so without a cache rebuild.
#
# Runs as root on Ubuntu 24.04. Kept well under the five minutes the cache allows.
#
# The rest of the environment is set in the cloud environment's settings and on GitHub; cloud/README.md walks
# through it:
# - Variables: DISPLAY=:99 and ALSOFT_DRIVERS=null. LÖVE needs a display even windowless.
# - Network: Limited with package managers allowed, the default.
# - GitHub: connect through the Claude GitHub App installed on only your game repo, your copy of this one and, if
#   you publish, your public fork of the game, and attach the first two to each session. Sessions then reach only
#   the repos they started with. Attach the fork too only to a session meant for publishing (cloud/publish.sh).
#   Don't run /web-setup and don't set GH_TOKEN: both hand the session a token that reaches every repo the
#   account can.
set -euo pipefail

LUA_LANGUAGE_SERVER_VERSION=3.15.0

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
# xvfb + mesa: a display with llvmpipe OpenGL for the game's window and screenshots
# the x and audio libraries: what the LÖVE AppImage expects from the system rather than bundling
apt-get install -y -q --no-install-recommends \
  xvfb xauth x11-utils mesa-utils libgl1-mesa-dri libglx-mesa0 libegl1 libgles2 \
  libx11-6 libxext6 libxrandr2 libxcursor1 libxi6 libxinerama1 libxss1 libxxf86vm1 libxkbcommon0 \
  libwayland-client0 libwayland-cursor0 libwayland-egl1 libdecor-0-0 libdbus-1-3 libudev1 \
  libasound2t64 libpulse0 \
  ffmpeg python3-pil lua5.1

if [ ! -x /opt/lua-language-server/bin/lua-language-server ]; then
  mkdir -p /opt/lua-language-server
  release="https://github.com/LuaLS/lua-language-server/releases/download/$LUA_LANGUAGE_SERVER_VERSION"
  curl -fsSL "$release/lua-language-server-$LUA_LANGUAGE_SERVER_VERSION-linux-x64.tar.gz" \
    | tar -xz -C /opt/lua-language-server
fi
ln -sf /opt/lua-language-server/bin/lua-language-server /usr/local/bin/lua-language-server
ln -sf /usr/bin/luac5.1 /usr/local/bin/luac

# Claude's user instructions inside the VM, the one ~/.claude file a cloud session loads: a session with two
# repos runs no hooks, so it is told to bootstrap, wherever the checkouts land.
CLAUDE_HOME="$HOME/.claude"
mkdir -p "$CLAUDE_HOME"
cat > "$CLAUDE_HOME/findControl.sh" <<'EOF'
#!/bin/bash
# Prints the panelAttackControl checkout's path, wherever the session cloned it and whatever the clone is
# named: it is the folder holding both panelAttackControl and cloud/bootstrap.sh.
print_first_control() {
  while read -r candidate; do
    if [ -f "$candidate/panelAttackControl" ] && [ -f "$candidate/cloud/bootstrap.sh" ]; then
      (cd "$candidate" && pwd)
      return 0
    fi
  done
  return 1
}
# next to the session's folder first; searching the whole disk only when that misses
printf '%s\n' "$PWD" "$PWD"/*/ "$PWD"/../*/ | print_first_control && exit 0
find / -maxdepth 5 -type f -path '*/cloud/bootstrap.sh' -not -path '/proc/*' 2>/dev/null \
  | sed 's#/cloud/bootstrap.sh$##' | print_first_control
EOF
chmod +x "$CLAUDE_HOME/findControl.sh"

cat > "$CLAUDE_HOME/CLAUDE.md" <<'EOF'
# Panel Attack cloud environment

This session researches and fixes Panel Attack in the repos it started with, and everything it makes stays in
them: commits go only to new branches named `cloud/<topic>` pushed to the checkouts' own `origin`, and pull
requests only to those repos. Nothing goes to any other repo, a gist, a paste site or any other public place, and
commits, pull requests and comments carry no Claude attribution. The one exception: when the user asks to
publish a `cloud/` branch in a session started with their public fork attached, `cloud/publish.sh` pushes it to
that fork as `review/<topic>`. Never attach a repo the session did not start with.

Before anything else, run `bash "$(~/.claude/findControl.sh)/cloud/bootstrap.sh"` and read `cloud/CLAUDE.md` in
the checkout `~/.claude/findControl.sh` prints.
EOF
