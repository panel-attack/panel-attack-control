# Regression checks

Two checks meant to run unattended, from a scheduler, each against a game checkout kept only for them: both can move
the checkout to the latest of a branch first (`--update`), and they refuse a checkout with changes. Both watch the game's
development branch, `main`, so a problem is found before a release has it.

## perfRegressions.py: update time and memory

Plays `perf/frameTimes` with no window, compares it with the last run, and reports a scenario whose update time or
Lua heap grew. `python3 regressionChecks/perfRegressions.py --help` lists its flags; results go to
`~/Library/Logs/PanelAttackRegressionChecks/perf` unless `--results` says otherwise, and a regression or failed run
shows a macOS notification unless `--no-notify` is given.

On macOS, `local.panelattack.perfRegressions.plist` is a launchd template that runs it at 3:00 each day:

1. Copy it to `~/Library/LaunchAgents/`.
2. Replace `HARNESS` with the absolute path of this repo and `CHECKOUT` with the absolute path of the game
   checkout kept for the job. Check that `LOVE` names your LÖVE binary (`/Applications/love.app/...` is where the
   LÖVE installer puts it) and that `PATH` reaches `git` and `python3`.
3. `launchctl bootstrap gui/$UID ~/Library/LaunchAgents/local.panelattack.perfRegressions.plist`

Its output and errors go to `/tmp/panel-attack-perfRegressions.out` and `.err`; `latest-summary.md` at the top of
the results folder is the last run's report. On Linux, run the same command from cron or a systemd timer.

## exploreFailures.py: crashes, errors and stuck screens

Runs the `verify/offline` suite and a few `explore/monkey` runs, each on a fresh profile, then checks every game log
for ERROR and WARN lines. Each run gets a folder under `~/Library/Logs/PanelAttackRegressionChecks/explore` (or
`--results`) with `summary.txt` saying what failed and the command that replays each failure. It exits 0 when
nothing failed, so any scheduler can run it:

```bash
python3 regressionChecks/exploreFailures.py --checkout=/path/to/panel-game --update=upstream/main
```
