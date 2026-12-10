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

You need Python 3, git and [LÖVE](https://love2d.org) at the version the game asks for. `diagnostics` also needs
`lua-language-server`.

1. Clone this repo anywhere:

   ```bash
   git clone https://github.com/panel-attack/panel-attack-control.git
   ```

2. Put `panelAttackControl` on your PATH, for example with a link:

   ```bash
   ln -s "$PWD/panel-attack-control/panelAttackControl" /usr/local/bin/panelAttackControl
   ```

3. If `love` isn't on your PATH, set `LOVE` to the LÖVE binary, such as
   `LOVE=/Applications/love.app/Contents/MacOS/love` on macOS.

## Using it from a game checkout

Run it from anywhere inside a [panel-game](https://github.com/panel-attack/panel-game) checkout. The game needs no
changes: the tool opens LÖVE on its own runtime (`panelAttackControlRuntime/`), which mounts that checkout's game
at its root and the runtime at `tools/panelAttackControlRuntime`, so every checkout and branch runs the same
commands against its own code.

Each branch gets its own save profile (`panel-attack-testing-<branch>`), so runs never touch your own settings,
replays or saves; `--profile=NAME` picks another. A command gets a game of its own that closes when it ends; with
`run --queue` it runs in a shared game that stays open for the next one. `--window=none` runs without a window,
which is what tests and measurements want.

## What is in here

- `panelAttackControl` - the command line tool.
- `panelAttackControlRuntime/` - the Lua runtime that runs inside the game, and its commands under `scripts/`: a
  Lua file whose first lines are a `---` description is a command, named by its path (`verify/offline/options`).
  `CLAUDE.md` says what each folder is for.
- `panelAttackControlRuntime/cpu/` - the computer player work: the CPU debugger, a window for watching CPU games and
  puzzles frame by frame, and the CPU tests. The CPU commands are under `scripts/cpu/`.
- `cpu/` - Python reports over CPU sweeps and reviews (`cpu/README.md`).
- `guides/` - building the media and pages of the website's guides.
- `regressionChecks/` - unattended checks of a game checkout: update time and memory against the last run, and
  exploration for crashes (`regressionChecks/README.md`).
- `cloud/` - setting up a Claude Code cloud environment that runs the game (`cloud/README.md`).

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
License.
