#!/usr/bin/env python3
"""Play every challenge difficulty on a number of seeds at once, and merge what each game measured into one ledger.

Runs cpu/challenge --seeds=N for difficulties 1 to 8 side by side, each in a game of its own, against the checkout
in the current folder, the way panelAttackControl always runs. Each run writes challenge.json into its results
folder; this reads them back and writes into the output folder:

  ledger.md     a table per difficulty, a row per stage: wins of N, losses, ties, timeouts, thin frames, close
                calls, the lowest cover, mean GPM and mean frames a game
  ledger.json   every run's challenge.json, by difficulty
  dN.log        what the run of difficulty N printed

The words are the game's docs/Glossary.md; cpu/challenge --help says what each number counts.

Usage, from the game checkout:
  python3 <harness>/tools/challengeSweep.py --cpu=StateBasedCPU --seeds=10
  python3 <harness>/tools/challengeSweep.py --cpu=StateBasedCPU --seeds=2 --difficulties=6,7,8 --out=/tmp/sweep
Any other flag, such as --start, --frames, --set or --close, is handed on to every cpu/challenge run.
"""

import argparse
import json
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

TOOL = Path(__file__).resolve().parent.parent / "panelAttackControl"
RESULTS = re.compile(r"^-- \S+.* results (\S+)$", re.MULTILINE)


def play(difficulty, cpu, seeds, passed_on, out):
    """One difficulty's run, in a game of its own. Returns its challenge.json, or None when it wrote none."""
    command = [sys.executable, str(TOOL), "--window=none", "cpu/challenge", "--cpu=" + cpu,
               "--difficulty=%d" % difficulty, "--seeds=%d" % seeds] + passed_on
    printed = subprocess.run(command, capture_output=True, text=True).stdout
    (out / ("d%d.log" % difficulty)).write_text(printed)
    found = RESULTS.search(printed)
    measured = found and Path(found.group(1)) / "challenge.json"
    if not (measured and measured.is_file()):
        print("difficulty %d wrote no challenge.json; see %s" % (difficulty, out / ("d%d.log" % difficulty)), flush=True)
        return None
    print("difficulty %d done" % difficulty, flush=True)

    return json.loads(measured.read_text())


def lowest(values):
    present = [value for value in values if value is not None]

    return min(present) if present else None


def stage_row(stage, games):
    count = len(games)
    outcomes = [game["outcome"] for game in games]
    low = lowest(game.get("lowestCover") for game in games)

    return "| %d | %d/%d | %d | %d | %d | %d | %d | %s | %.1f | %.0f |" % (
        stage, outcomes.count("won"), count, outcomes.count("lost"), outcomes.count("tied"), outcomes.count("timed out"),
        sum(game["thin"] for game in games), sum(game["closeCalls"] for game in games), "-" if low is None else low,
        sum(game["gpm"] for game in games) / count, sum(game["frames"] for game in games) / count)


def ledger(runs, seeds):
    lines = ["# Challenge sweep, %s on %d seeds a stage" % (next(iter(runs.values()))["cpu"], seeds), ""]
    for difficulty in sorted(runs):
        run = runs[difficulty]
        summary = run["summary"]
        lines += ["## Difficulty %d: won %d of %d, close calls at cover <= %d" % (
                      difficulty, summary["won"], summary["games"], run["closeCover"]), "",
                  "| stage | wins | lost | tied | timed out | thin | close | lowest cover | mean GPM | mean frames |",
                  "|---|---|---|---|---|---|---|---|---|---|"]
        stages = {}
        for game in run["games"]:
            stages.setdefault(game["stage"], []).append(game)
        lines += [stage_row(stage, stages[stage]) for stage in sorted(stages)]
        lines.append("")

    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cpu", required=True, help="a folder under common/engine/computerPlayers")
    parser.add_argument("--seeds", type=int, default=10, help="seeds every stage is played on, 10 by default")
    parser.add_argument("--difficulties", default="1,2,3,4,5,6,7,8", help="which difficulties, all 8 by default")
    parser.add_argument("--out", help="where the ledger goes, a new folder under /tmp/panel-verify/challengeSweep by default")
    args, passed_on = parser.parse_known_args()

    difficulties = [int(difficulty) for difficulty in args.difficulties.split(",")]
    out = Path(args.out or "/tmp/panel-verify/challengeSweep/" + time.strftime("%Y%m%d-%H%M%S"))
    out.mkdir(parents=True, exist_ok=True)
    started = time.time()
    with ThreadPoolExecutor(len(difficulties)) as pool:
        played = pool.map(lambda difficulty: play(difficulty, args.cpu, args.seeds, passed_on, out), difficulties)
        runs = {difficulty: run for difficulty, run in zip(difficulties, played) if run}
    if not runs:
        sys.exit("no run wrote challenge.json")

    text = ledger(runs, args.seeds)
    (out / "ledger.md").write_text(text)
    (out / "ledger.json").write_text(json.dumps({str(difficulty): run for difficulty, run in runs.items()}, indent=1))
    print(text)
    print("-- %d of %d difficulties in %ds, ledger %s" % (len(runs), len(difficulties), time.time() - started,
                                                          out / "ledger.md"))
    sys.exit(0 if len(runs) == len(difficulties) else 1)


if __name__ == "__main__":
    main()
