# panelAttackControl

`panelAttackControl` mounts `panelAttackControlRuntime` into a game checkout at `tools/panelAttackControlRuntime` and
runs it there. A Lua file under `panelAttackControlRuntime/scripts/` whose first lines are a `---` description is a
command, named by its path under `scripts/` (`verify/offline/options`); a file without one is a helper the commands
require.

## What each folder is for

The tool works with any game checkout, so what is kept here is what is run again: checks, measurements and the
helpers they share. A script written to answer one question once goes in `scratch/`.

- `scripts/lib/` - helpers shared across folders: menu navigation, Challenge Mode runs, the film clock.
- `scripts/verify/` - checks that drive the game through a feature and fail when it misbehaves, run again whenever
  that feature changes.
- `scripts/verify/offline/` - the same, for every screen reachable without a server.
- `scripts/films/` - frame by frame films of a feature being played, for showing it rather than checking it.
- `scripts/achievements/` - checks and films of the achievements and the goals that unlock them.
- `scripts/menuScreen/` - walks and photographs of the main menu's levels, leaves and Settings panes.
- `scripts/cpu/` - measuring computer players: missions, challenge runs, tournaments, traces and films, and the
  headless match and mission they play in. `cpu/stateBased/` is for the state-based CPU alone.
- `scripts/league/` - the CPU league's offline and online series.
- `scripts/perf/` - measuring the game's own update time, memory and hottest functions, for the comparison
  `regressionChecks/perfRegressions.py` runs.
- `scripts/explore/` - bots that play the game on their own from a seed, looking for crashes, logged errors and stuck
  screens.
- `scripts/glossary/` - films and stills for the glossary.
- `scripts/puzzles/` - puzzle sets: capturing, studying and checking solutions.
- `scripts/session/`, `scripts/account/`, `scripts/replays/` - playing a session, signing in, watching replays.
- `scripts/debugger/` and `debugger/` - the CPU debugger.
- `scripts/scratch/` - one-off scripts. Ignored by git; nothing here is committed.
- `tests/` - the runtime's own tests, run by `selfTest`.
- `tools/` - Python reports over sweep and review results.
- `cloud/` - setting up and working in a cloud session.
- `regressionChecks/` (at the repo root) - unattended checks of a game checkout, for a scheduler to run:
  `perfRegressions.py` compares update time and memory with the last run, and `exploreFailures.py` runs the offline
  suite and `explore/monkey` on fresh profiles and reports what failed.

`scripts/`, `debugger/` and `tests/` are under `panelAttackControlRuntime/`; `tools/` and `cloud/` are at the repo
root. Some commands and tests need code only certain game checkouts have (a computer player, its missions) and fail
to load elsewhere.
