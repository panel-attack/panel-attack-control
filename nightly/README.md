# Nightly runs

Two jobs meant to run unattended once a night, each against a game checkout kept only for them: both can move the
checkout to the latest of a branch first (`--update`), and they refuse a checkout with changes.

## perfNightly.py: update time and memory

Plays `perf/frameTimes` with no window, compares it with the last night's run, and reports a scenario whose update
time or Lua heap grew. `python3 nightly/perfNightly.py --help` lists its flags; results go to
`~/Library/Logs/PanelAttackNightly/perf` unless `--results` says otherwise, and a regression or failed run shows a
macOS notification unless `--no-notify` is given.

On macOS, `local.panelattack.perfNightly.plist` is a launchd template that runs it at 3:00:

1. Copy it to `~/Library/LaunchAgents/`.
2. Replace `HARNESS` with the absolute path of this repo and `CHECKOUT` with the absolute path of the game
   checkout kept for the job. Check that `LOVE` names your LÖVE binary (`/Applications/love.app/...` is where the
   LÖVE installer puts it) and that `PATH` reaches `git` and `python3`.
3. `launchctl bootstrap gui/$UID ~/Library/LaunchAgents/local.panelattack.perfNightly.plist`

Its output and errors go to `/tmp/panel-attack-perfNightly.out` and `.err`; `latest-summary.md` at the top of the
results folder is the last night's report. On Linux, run the same command from cron or a systemd timer.

## exploreNightly.py: crashes, errors and stuck screens

Runs the `verify/offline` suite and a few `explore/monkey` runs, each on a fresh profile, then checks every game log
for ERROR and WARN lines. Each night gets a folder under `~/Library/Logs/PanelAttackNightly/explore` (or
`--results`) with `summary.txt` saying what failed and the command that replays each failure. It exits 0 when
nothing failed, so any scheduler can run it:

```bash
python3 nightly/exploreNightly.py --checkout=/path/to/panel-game --update=upstream/beta
```
