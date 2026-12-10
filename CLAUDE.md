# panelAttackControl

`panelAttackControl` mounts `panelAttackControlRuntime` into a game checkout at `tools/panelAttackControlRuntime` and
runs it there. A Lua file under `panelAttackControlRuntime/scripts/` whose first lines are a `---` description is a
command, named by its path under `scripts/` (`verify/offline/options`); a file without one is a helper the commands
require.

## What each folder is for

The tool works with any game checkout, so what is kept here is what is run again: checks, measurements and the
helpers they share. A script written to answer one question once goes in `scripts/scratch/`.

At the repo root:

- `panelAttackControl`, `panelAttackControlTests.py` - the command line tool and its tests.
- `panelAttackControlRuntime/` - the Lua runtime the tool runs inside the game, below.
- `cpu/` - Python reports over CPU sweeps and reviews, run outside the game.
- `guides/` - building the website's guides: `glossaryClips/` encodes the glossary's films, `puzzleGuide/` the puzzle
  guide, `achievements/` the achievements page.
- `regressionChecks/` - unattended checks of a game checkout, for a scheduler to run: `perfRegressions.py` compares
  update time and memory with the last run, and `exploreFailures.py` runs the offline suite and `explore/monkey` on
  fresh profiles and reports what failed.
- `cloud/` - setting up and working in a cloud session.

In `panelAttackControlRuntime/`, the runtime's own modules sit at the top, beside:

- `tests/` - the runtime's own tests, run by `selfTest`.
- `cpu/` - everything for computer players that is not a command: `debugger/` (the CPU debugger's scene, tracks
  and catalog), `useCases/` (puzzle files the CPU is measured on) and `tests/` (the CPU tests `selfTest` runs).
- `scripts/` - the commands and the helpers they require:
  - `lib/` - helpers shared across folders: menu navigation, Challenge Mode runs, filming a game and its clock,
    putting a player on a level, running work with the log turned down.
  - `verify/` - checks that drive the game through a feature and fail when it misbehaves, run again whenever that
    feature changes; `verify/offline/` covers every screen reachable without a server.
  - `cpu/` - measuring computer players: missions, challenge runs, tournaments, traces and films, and the headless
    match and mission they play in. `cpu/stateBased/` is for the state-based CPU alone, `cpu/league/` plays the CPU
    league's offline and online series, and `cpu/debugger` opens the CPU debugger.
  - `films/` - frame by frame films of a feature being played, for showing it rather than checking it.
  - `achievements/` - checks and films of the achievements and the goals that unlock them.
  - `menuScreen/` - walks and photographs of the main menu's levels, leaves and Settings panes.
  - `perf/` - measuring the game's own update time, memory and hottest functions, for `perfRegressions.py`.
  - `explore/` - bots that play the game on their own from a seed, looking for crashes, logged errors and stuck
    screens.
  - `glossary/` - films and stills for the glossary.
  - `puzzles/` - puzzle sets: capturing, studying and checking solutions.
  - `session/`, `account/`, `replays/`, `translations/` - playing a session, signing in, watching replays, capturing
    the translation build's screenshots.
  - `scratch/` - one-off scripts. Ignored by git; nothing here is committed.

Some commands and tests need code only certain game checkouts have (a computer player, its missions) and fail to load
elsewhere.
