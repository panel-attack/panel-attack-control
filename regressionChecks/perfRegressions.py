#!/usr/bin/env python3
"""Run perf/frameTimes on a game checkout and compare it with the last run, to find where update time or memory grew.

  perfRegressions.py run --checkout=DIR [--results=DIR] [--update=REMOTE/BRANCH] [--passes=N] [--timeout=SECONDS] [--no-notify]
  perfRegressions.py compare PREVIOUS CURRENT

run plays perf/frameTimes with no window in --checkout, under a save profile of its own, --passes times (2 by default)
in a game each, into a new timestamped folder of --results (~/Library/Logs/PanelAttackRegressionChecks/perf by default). Each
scenario keeps the pass with the lowest p99, so one disturbed pass on a busy machine does not raise an alarm, and a
pass that fails or hangs leaves the others to measure; the passes are kept as perf-pass<N>.json and the merge as
perf.json, beside run.log and summary.md. --update first fetches REMOTE and checks its BRANCH out detached, and refuses
a checkout with changes, so point it only at a checkout kept for this. The run is compared with the latest earlier
folder holding a perf.json; the summary is also copied to latest-summary.md at the top of --results. A failed run or a
regression shows a macOS notification unless --no-notify is given.

compare prints the summary of two perf.json files or the run folders holding them.

A regression is a scenario whose p50 or p99 update time rose more than 20% (and more than UPDATE_FLOOR_MS), whose Lua
heap after the scenario rose more than 10% (and more than LUA_HEAP_FLOOR_MB), or which the last run had and this one
lacks. The p50 catches work added to every frame, which can leave the p99 lower: the slowest frames are the JIT's.

Exit status: 0 when nothing regressed, 1 when something did, 2 when the run failed or an input cannot be read.
"""

import argparse
import datetime
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HARNESS = Path(__file__).resolve().parent.parent / "panelAttackControl"
DEFAULT_RESULTS = Path.home() / "Library/Logs/PanelAttackRegressionChecks/perf"
RESULT_FILE = "perf.json"
SUMMARY_FILE = "summary.md"
LATEST_SUMMARY = "latest-summary.md"
# its own save profile, so a check never shares a game or settings with a session's runs
PROFILE = "panel-attack-testing-perfRegressions"
P50_LIMIT = 0.20
P99_LIMIT = 0.20
LUA_HEAP_LIMIT = 0.10
# Below these a rise is within the noise of two runs on one machine, whatever its share
UPDATE_FLOOR_MS = 0.05
LUA_HEAP_FLOOR_MB = 0.5
DEFAULT_PASSES = 2
# A pass takes about nine minutes. A pass that hangs is given up on at this, and the other passes still measure.
DEFAULT_TIMEOUT_SECONDS = 15 * 60
TOP_FUNCTIONS_SHOWN = 5
NOTIFICATION_TITLE = "Panel Attack perf regressions"


class Unreadable(Exception):
    pass


def read_run(path):
    """A perf.json, from the file named or the run folder holding it."""
    path = Path(path)
    if path.is_dir():
        path = path / RESULT_FILE
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError) as error:
        raise Unreadable("cannot read %s: %s" % (path, error))


def scenarios_by_name(run):
    return {scenario["name"]: scenario for scenario in run.get("scenarios", [])}


def best_of_passes(passes):
    """One run from several passes over the same scenarios, each scenario taken whole from the pass with its lowest
    p99, in the order the scenarios were first played."""
    best = {}
    for one_pass in passes:
        for scenario in one_pass.get("scenarios", []):
            kept = best.get(scenario["name"])
            if kept is None or scenario["updateMs"]["p99"] < kept["updateMs"]["p99"]:
                best[scenario["name"]] = scenario
    merged = dict(passes[0])
    merged["scenarios"] = list(best.values())
    merged["passes"] = len(passes)

    return merged


def rose_past(previous, current, limit, floor):
    return current > previous * (1 + limit) and current - previous > floor


def regressions(previous, current, p50_limit=P50_LIMIT, p99_limit=P99_LIMIT, lua_heap_limit=LUA_HEAP_LIMIT):
    """Every scenario of the previous run that got slower or heavier, or is gone, in the previous run's order."""
    found = []
    now = scenarios_by_name(current)
    for before in previous.get("scenarios", []):
        name = before["name"]
        after = now.get(name)
        if after is None:
            found.append({"scenario": name, "metric": "missing", "previous": None, "current": None})
            continue
        for metric, limit in (("p50", p50_limit), ("p99", p99_limit)):
            update_before, update_after = before["updateMs"][metric], after["updateMs"][metric]
            if rose_past(update_before, update_after, limit, UPDATE_FLOOR_MS):
                found.append({"scenario": name, "metric": metric, "previous": update_before, "current": update_after})
        heap_before, heap_after = before["memoryMB"]["luaAfter"], after["memoryMB"]["luaAfter"]
        if rose_past(heap_before, heap_after, lua_heap_limit, LUA_HEAP_FLOOR_MB):
            found.append({"scenario": name, "metric": "luaHeap", "previous": heap_before, "current": heap_after})

    return found


def rising_functions(previous_scenario, current_scenario):
    """The sampled functions whose share of a scenario's samples rose, most first. A function outside the previous
    run's list counts from zero."""
    before = {row["name"]: row["share"] for row in previous_scenario.get("topFunctions", [])}
    rows = []
    for row in current_scenario.get("topFunctions", []):
        change = row["share"] - before.get(row["name"], 0.0)
        if change > 0:
            rows.append({"name": row["name"], "share": row["share"], "change": change})
    rows.sort(key=lambda row: (-row["change"], row["name"]))

    return rows


def percent_change(previous, current):
    if not previous:
        return "new"

    return "%+.0f%%" % ((current - previous) / previous * 100)


def describe(regression):
    metric = regression["metric"]
    if metric == "missing":
        return "%s is missing from this run" % regression["scenario"]
    if metric in ("p50", "p99"):
        return "%s %s %.3fms -> %.3fms (%s)" % (regression["scenario"], metric, regression["previous"],
                                                regression["current"],
                                                percent_change(regression["previous"], regression["current"]))

    return "%s Lua heap after %.1fMB -> %.1fMB (%s)" % (regression["scenario"], regression["previous"],
                                                        regression["current"],
                                                        percent_change(regression["previous"], regression["current"]))


def checkout_line(run):
    checkout = run.get("checkout")
    if not checkout:
        return "unknown checkout"

    return "%s %s%s (%s)" % (checkout.get("commit", "?")[:10], checkout.get("subject", ""),
                             " with uncommitted changes" if checkout.get("dirty") else "", checkout.get("branch", "?"))


def summary(previous, current, found):
    """The run's summary as markdown: the verdict, every scenario against the last run, and for each regressed
    scenario the functions that now take a bigger share of its samples."""
    lines = ["# Perf regressions: %s" % ("%d regression%s" % (len(found), "" if len(found) == 1 else "s")
                                          if found else "no regressions"), ""]
    lines.append("- this run: %s" % checkout_line(current))
    if previous is not None:
        lines.append("- last run: %s" % checkout_line(previous))
    lines.append("")
    for regression in found:
        lines.append("- **%s**" % describe(regression))
    if found:
        lines.append("")

    before = scenarios_by_name(previous) if previous is not None else {}
    lines.append("| scenario | frames | p50 ms | p99 ms | max ms | Lua heap after MB | footprint MB |")
    lines.append("|---|---|---|---|---|---|---|")
    for scenario in current.get("scenarios", []):
        update, memory = scenario["updateMs"], scenario["memoryMB"]
        last = before.get(scenario["name"])
        p50, p99 = "%.3f" % update["p50"], "%.3f" % update["p99"]
        heap = "%.1f" % memory["luaAfter"]
        if last:
            p50 += " (was %.3f, %s)" % (last["updateMs"]["p50"], percent_change(last["updateMs"]["p50"], update["p50"]))
            p99 += " (was %.3f, %s)" % (last["updateMs"]["p99"], percent_change(last["updateMs"]["p99"], update["p99"]))
            heap += " (was %.1f, %s)" % (last["memoryMB"]["luaAfter"],
                                         percent_change(last["memoryMB"]["luaAfter"], memory["luaAfter"]))
        footprint = memory.get("footprintAfter")
        lines.append("| %s | %d | %s | %s | %.2f | %s | %s |" % (
            scenario["name"], update["frames"], p50, p99, update["max"], heap,
            "%.0f" % footprint if footprint is not None else "?"))

    now = scenarios_by_name(current)
    for name in sorted({regression["scenario"] for regression in found if regression["metric"] != "missing"}):
        lines += ["", "## %s" % name, "", "Most sampled now:"]
        for row in now[name].get("topFunctions", [])[:TOP_FUNCTIONS_SHOWN]:
            lines.append("- %.1f%% %s" % (row["share"] * 100, row["name"]))
        rising = rising_functions(before[name], now[name])[:TOP_FUNCTIONS_SHOWN]
        if rising:
            lines += ["", "Share rose most since the last run:"]
            for row in rising:
                lines.append("- %.1f%% %s (+%.1f points)" % (row["share"] * 100, row["name"], row["change"] * 100))

    return "\n".join(lines) + "\n"


def previous_run(results, current_folder):
    """The latest run folder before this one that holds a result, or None."""
    earlier = [folder for folder in sorted(results.iterdir())
               if folder.is_dir() and folder.name < current_folder.name and (folder / RESULT_FILE).is_file()]

    return earlier[-1] if earlier else None


def git(game, *args):
    return subprocess.check_output(["git", "-C", str(game)] + list(args), stderr=subprocess.STDOUT).decode().strip()


def checkout_of(game):
    return {
        "commit": git(game, "rev-parse", "HEAD"),
        "subject": git(game, "log", "-1", "--format=%s"),
        "branch": git(game, "rev-parse", "--abbrev-ref", "HEAD"),
        "dirty": bool(git(game, "status", "--porcelain", "--untracked-files=no")),
    }


def update_checkout(game, target):
    """Fetches REMOTE and checks REMOTE/BRANCH out detached, refusing a checkout with changes."""
    remote = target.split("/", 1)[0]
    if git(game, "status", "--porcelain", "--untracked-files=no"):
        raise Unreadable("%s has uncommitted changes; --update only works on a checkout kept for this" % game)
    git(game, "fetch", "--quiet", remote)
    git(game, "checkout", "--quiet", "--detach", target)


def notify(message):
    subprocess.run(["osascript", "-e", "on run argv", "-e", "display notification (item 1 of argv) with title (item 2 of argv)",
                    "-e", "end run", message, NOTIFICATION_TITLE], check=False)


def write_summary(results, folder, text):
    (folder / SUMMARY_FILE).write_text(text)
    shutil.copyfile(folder / SUMMARY_FILE, results / LATEST_SUMMARY)


def run_check(arguments):
    game = Path(arguments.checkout).resolve()
    results = Path(arguments.results).expanduser()
    folder = results / datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)
    try:
        if arguments.update:
            update_checkout(game, arguments.update)
        checkout = checkout_of(game)
    except (Unreadable, subprocess.CalledProcessError) as error:
        output = getattr(error, "output", b"") or b""
        return failed(results, folder, "could not prepare %s: %s %s" % (game, error, output.decode().strip()), arguments)

    passes, pass_failures = [], []
    with open(folder / "run.log", "w") as log:
        for number in range(1, arguments.passes + 1):
            pass_file = folder / ("perf-pass%d.json" % number)
            command = [sys.executable, str(HARNESS), "--window=none", "--profile=" + PROFILE,
                       "--timeout=%d" % arguments.timeout, "perf/frameTimes", "--out=" + str(pass_file)]
            log.write("== pass %d\n" % number)
            log.flush()
            status = subprocess.run(command, cwd=str(game), stdout=log, stderr=subprocess.STDOUT).returncode
            if status == 0 and pass_file.is_file():
                passes.append(read_run(pass_file))
            else:
                pass_failures.append("pass %d of %d failed with exit %d; see %s" % (number, arguments.passes, status,
                                                                                  folder / "run.log"))
    if not passes:
        return failed(results, folder, "\n".join(pass_failures), arguments)

    result_file = folder / RESULT_FILE
    current = best_of_passes(passes)
    current["checkout"] = checkout
    result_file.write_text(json.dumps(current, indent=2))
    last = previous_run(results, folder)
    previous = read_run(last) if last else None
    found = regressions(previous, current) if previous is not None else []
    text = summary(previous, current, found)
    if pass_failures:
        text += "\n" + "\n".join("- " + failure for failure in pass_failures) + "\n"
    if previous is None:
        text += "\nFirst run in %s, nothing to compare with.\n" % results
    write_summary(results, folder, text)
    print(text)
    if found:
        if arguments.notify:
            notify("%d regression%s: %s" % (len(found), "" if len(found) == 1 else "s", describe(found[0])))
        return 1

    return 0


def failed(results, folder, reason, arguments):
    write_summary(results, folder, "# Perf regressions: the run failed\n\n%s\n" % reason)
    print(reason, file=sys.stderr)
    if arguments.notify:
        notify("The run failed: " + reason)

    return 2


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    run_parser = commands.add_parser("run", help="profile a checkout and compare with the last run")
    run_parser.add_argument("--checkout", required=True, help="the Panel Attack checkout to profile")
    run_parser.add_argument("--results", default=str(DEFAULT_RESULTS), help="where run folders go")
    run_parser.add_argument("--update", help="REMOTE/BRANCH to fetch and check out detached first")
    run_parser.add_argument("--passes", type=int, default=DEFAULT_PASSES, help="games to measure each scenario in")
    run_parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT_SECONDS, help="seconds before a pass is failed")
    run_parser.add_argument("--no-notify", dest="notify", action="store_false", help="never show a notification")
    compare_parser = commands.add_parser("compare", help="summarize two runs")
    compare_parser.add_argument("previous")
    compare_parser.add_argument("current")
    arguments = parser.parse_args()

    try:
        if arguments.command == "run":
            return run_check(arguments)
        previous, current = read_run(arguments.previous), read_run(arguments.current)
    except Unreadable as error:
        print(error, file=sys.stderr)
        return 2
    found = regressions(previous, current)
    print(summary(previous, current, found))

    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
