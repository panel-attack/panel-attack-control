# panelAttackControl

Runs and tests [Panel Attack](https://github.com/panel-attack/panel-game) from the command line. Each command plays
in a real game, driven by a script instead of a controller: it walks the menus, plays matches, takes screenshots,
films frame by frame and checks what the game did. People and coding agents use it the same way, to launch the
game, run its tests and see a change working.

```bash
panelAttackControl test --filter=StackTests            # the game's unit tests, failures only
panelAttackControl verify/vsSelfMatch                   # play a Vs Self match through the menus
panelAttackControl --window=none suite verify/offline   # every check of the screens reachable without a server
panelAttackControl list                                 # every command
panelAttackControl help <command>                       # what a command does and its flags
```

Each command prints its log as it runs, then its result and a results folder holding the log, the game's log,
`result.json` and the screenshots in `shots/`. It exits 0 when the command passes.

## Installing

You need:

- Python 3.8 or later and git.
- [LÖVE](https://love2d.org) 12, still a development build. The game's
  [love2d-12.0 release](https://github.com/panel-attack/panel-game/releases/tag/love2d-12.0) has one for Linux; for
  macOS and Windows take one from LÖVE's
  [GitHub Actions builds](https://github.com/love2d/love/actions) on the `12.0-development` branch. The game's
  `.github/love-version.txt` names the build it is tested with. An older LÖVE stops at start with a message saying so.
- `lua-language-server`, only for `diagnostics`.

1. Clone this repo beside your [panel-game](https://github.com/panel-attack/panel-game) checkout (anywhere works):

   ```bash
   git clone https://github.com/panel-attack/panel-attack-control.git
   ```

2. Put `panelAttackControl` on your PATH, for example with a link:

   ```bash
   ln -s "$PWD/panel-attack-control/panelAttackControl" /usr/local/bin/panelAttackControl
   ```

3. The tool runs `love` from your PATH. If that isn't LÖVE 12, set `LOVE` to the binary, such as
   `LOVE=/Applications/love.app/Contents/MacOS/love` on macOS.

4. From inside the game checkout, check it works:

   ```bash
   panelAttackControl list
   ```

For a cloud environment instead, see [cloud/README.md](cloud/README.md).

## Using it from a game checkout

Run it from anywhere inside a panel-game checkout: that checkout is the game it runs. The game needs no
changes: the tool opens LÖVE on its own runtime (`panelAttackControlRuntime/`), which mounts the checkout's game
at its root and the runtime at `tools/panelAttackControlRuntime`, so every checkout and branch runs the same
commands against its own code.

Each branch gets its own save profile (`panel-attack-testing-<branch>`), so runs never touch your own settings,
replays or saves; `--profile=NAME` picks another. The tool's options, such as `--window=none` and `--profile`, go
before the command; anything after it is the command's own flags. A command gets a game of its own; with `run --queue`
it runs in a shared game that stays open for the next one. `--window=none` runs without a window, which is what tests
and measurements want.

Games open behind your windows without taking the keyboard. When a command ends, its window stays open for the next
one, which starts over in it: the game closes everything it loaded and boots again, so it runs the code and assets on
disk just as a new game would. A window nothing has used for 10 minutes closes itself, and `close` closes them all.
`--front` opens a game in front of the other windows and closes it after its command; `launch` and the commands made
for watching or playing open in front too.

`panelAttackControl list` lists every command and `panelAttackControl help <command>` says what one does and its
flags. To add a command, put a Lua file under `panelAttackControlRuntime/scripts/` whose first lines are a `---`
description; its path there is its name. `AGENTS.md` says which folder it belongs in and `CONTRIBUTING.md` the
rules it follows.

## What is in here

- `panelAttackControl` - the command line tool.
- `panelAttackControlRuntime/` - the Lua runtime that runs inside the game, and its commands under `scripts/`: a
  Lua file whose first lines are a `---` description is a command, named by its path (`verify/offline/options`).
- `panelAttackControlRuntime/cpu/` - the computer player work: the CPU debugger, a window for watching CPU games and
  puzzles frame by frame, and the CPU tests. The CPU commands are under `scripts/cpu/`.
- `cpu/` - Python reports over CPU sweeps and reviews (`cpu/README.md`).
- `guides/` - building the media and pages of the website's guides.
- `regressionChecks/` - unattended checks of a game checkout: update time and memory against the last run, and
  exploration for crashes (`regressionChecks/README.md`).
- `cloud/` - setting up a Claude Code cloud environment that runs the game (`cloud/README.md`).
- `lint/` - the lint rules every commit and pull request is checked against (`CONTRIBUTING.md`).

## Its own tests

```bash
python3 panelAttackControlTests.py          # the command line tool
panelAttackControl --window=none selfTest   # the runtime, run from a game checkout
```

Some commands and tests need code only certain game branches have, such as a particular computer player, and fail
to load elsewhere.

## License

The code is under the zlib license in `LICENSE`, as the game's code is. `guides/glossaryClips/fonts/Oswald-Bold.ttf` is
Copyright (C) 2016 The Oswald Project Authors (https://github.com/googlefonts/OswaldFont), under the SIL Open Font
License 1.1 in `guides/glossaryClips/fonts/OFL.txt` beside it.
