# Panel Attack in a Claude cloud environment

This folder sets up a cloud environment for Claude Code on the web, where sessions can run Panel Attack: run its
tests, play and film it on a virtual display, and fix problems in your own repos. Nothing in it names an account or
repo; a session works out which repos are yours from its checkouts and from the account `gh` is logged in as.

`cloud/CLAUDE.md` is what a session follows once it is running. This file is for the person setting it up.

## The repos

A session starts with two repos attached, and can reach only the repos it started with:

1. **A game repo to work in.** Either your fork of [panel-attack/panel-game](https://github.com/panel-attack/panel-game),
   or a private copy of it. GitHub forks of a public repo are public, so if you want the session's branches, pull
   requests and media kept private, make a private copy instead:

   ```bash
   gh repo create <you>/panel-game-private --private
   git clone --bare https://github.com/panel-attack/panel-game.git
   git -C panel-game.git push --mirror https://github.com/<you>/panel-game-private.git
   ```

2. **Your copy of panelAttackControl**: a fork of
   [panel-attack/panel-attack-control](https://github.com/panel-attack/panel-attack-control), or a copy pushed to an
   account of yours. It holds the LÖVE
   build sessions install (below), and a session reads the tool and these instructions from it.

3. **Optional: your public fork of panel-game**, only if you work in a private copy and want to send fixes
   upstream. A session started with it attached can publish a `cloud/<topic>` branch to it as `review/<topic>`
   (`cloud/publish.sh`) and give you a link to open the pull request yourself.

## One-time setup

1. **Build LÖVE.** Sessions run the LÖVE build pinned in `cloud/loveHash.txt`, downloaded from a release of your
   panelAttackControl repo. Enable Actions on that repo, then build it once (about 15 minutes) and again whenever
   `loveHash.txt` changes:

   ```bash
   gh workflow run buildLove.yml -R <you>/panel-attack-control -f hash=<the hash in cloud/loveHash.txt>
   ```

   To keep the releases in another repo instead, set `LOVE_RELEASE_REPO=<owner>/<repo>` in the environment.

2. **Create the environment** in Claude Code on the web:
   - **Setup script:** paste the whole of `cloud/setup.sh`. It installs the virtual display, ffmpeg, Lua and
     lua-language-server, and the instructions every session loads.
   - **Variables:** `DISPLAY=:99` and `ALSOFT_DRIVERS=null` (LÖVE needs a display even without a window).
     Optionally `GITHUB_OWNER=<you>` when `gh` is logged in as a different account than the one owning your repos.
   - **Network:** Limited, with package managers allowed (the default).

3. **Connect GitHub** through the Claude GitHub App, installed on only the repos above. Don't run `/web-setup` and
   don't set `GH_TOKEN`: both hand sessions a token that reaches every repo your account can.

## Starting a session

Attach the game repo and panelAttackControl. Attach your public fork too only for a session meant to publish. The
session runs `cloud/bootstrap.sh` first, which installs LÖVE, starts the virtual display, sets each checkout's git
identity to your name and GitHub noreply address, and puts `panelAttackControl` on the PATH.

## What a session will and won't do

`cloud/CLAUDE.md` holds the rules; in short, a session:

- commits only on new `cloud/<topic>` branches and pushes them only to the attached repos' `origin`;
- opens pull requests only on the attached repos, and never touches any other repo, except publishing to your fork
  when you ask;
- puts screenshots and videos into pull requests as GitHub attachments, and uploads them only to a private repo;
- uses no gists, paste sites, image hosts or web forms, and leaves Claude attribution out of commits, pull requests
  and comments.
