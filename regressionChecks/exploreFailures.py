#!/usr/bin/env python3
"""Explores a Panel Attack checkout unattended for failures: runs the verify/offline suite and a few explore/monkey
runs, each on a fresh profile, then checks every game log for ERROR and WARN lines.

Every run's results are copied into one folder per run, with summary.txt saying what failed and the command that
replays each failure. The summary is also printed, for the Claude session that runs the job to report. Exits 0 when
nothing failed.

    exploreFailures.py --checkout=PATH [--runs=3] [--minutes=10] [--seed=N] [--no-suite] [--update=upstream/alpha]
"""

import argparse
import datetime
import importlib.machinery
import importlib.util
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL = HERE.parent / "panelAttackControl"
# the tool itself, for the save and state folders it plays the game's profiles in on this platform
_loader = importlib.machinery.SourceFileLoader("panelAttackControl", str(TOOL))
tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("panelAttackControl", _loader))
_loader.exec_module(tool)
RESULTS_ROOT = Path.home() / "Library/Logs/PanelAttackRegressionChecks/explore"
LOVE_SAVE_ROOT = tool.LOVE_SAVE_ROOT
STATE_ROOT = tool.STATE_ROOT
PROFILE_PREFIX = "panel-attack-testing-explore-"
# the game's logger writes "<date> <time>.<ms> <level>:<message>", with WARN padded to ERROR's width
LOGGED_PROBLEM = re.compile(r"\d\d:\d\d:\d\d\.\d{3} ( WARN|ERROR):")
# the runtime's own warnings, not the game's: a screenshot asked of a game opened with --window=none
RUNTIME_WARNINGS = ["DebugShot has no pixels to read"]
# the runtime's line for a crash, written to the job's log and the game's output
CRASH_LINE = "FAILED crashed:"
# panelAttackControl's last words on each command: "-- passed in 63s, results <dir>", or "-- failed (exit 1): <message> in
# 4s, results <dir>" where a crash's message carries its traceback over several lines
RESULT = re.compile(r"^-- (?:(passed)|failed \(exit (\d+)\): (.*?)) in \d+s, results (\S+)$", re.MULTILINE | re.DOTALL)
SUITE_COMMAND = re.compile(r"^== (\S+)$", re.MULTILINE)
# the tool's exit statuses for a command it stopped itself
TIMED_OUT, OUT_OF_MEMORY = 124, 137
# how long past its own length a monkey run may take before it counts as hung: booting, loading and the clean slate
MONKEY_GRACE_SECONDS = 180
SUITE_TIMEOUT_SECONDS = 600


def logged_problems(text):
    """The lines of a game log that are the game's ERROR or WARN lines, or the runtime's crash report."""
    return [line for line in text.splitlines()
            if (LOGGED_PROBLEM.search(line) and not any(warning in line for warning in RUNTIME_WARNINGS))
            or CRASH_LINE in line]


def command_results(output):
    """Each command's outcome from panelAttackControl's output, in order: its name (None for a lone run), whether it passed,
    its exit status, the tool's message and its results folder."""
    commands = [(match.start(), match.group(1)) for match in SUITE_COMMAND.finditer(output)]
    results = []
    for result in RESULT.finditer(output):
        names = [name for start, name in commands if start < result.start()]
        passed = result.group(1) == "passed"
        results.append({"command": names[-1] if names else None, "passed": passed,
                        "status": 0 if passed else int(result.group(2)), "message": result.group(3),
                        "results": Path(result.group(4))})
    return results


def failure_kind(result, problems):
    """What went wrong in one command, in the words the summary uses, or None when nothing did."""
    if result["status"] == OUT_OF_MEMORY:
        return "memory over the limit"
    if result["status"] == TIMED_OUT:
        return "hung: the game stopped running the command"
    if any(CRASH_LINE in line for line in problems) or (result["message"] or "").startswith("crashed"):
        # the message's first line is the error, the lines after it its traceback
        return "crash" + (": " + result["message"].split("\n", 1)[0] if result["message"] else "")
    if not result["passed"]:
        return "failed: " + (result["message"] or "no message")
    if problems:
        return "logged %d ERROR or WARN lines" % len(problems)
    return None


def date_seed(date):
    """The first seed of a day's monkey runs, so each day explores somewhere new and a date names its seeds."""
    return int(date.strftime("%Y%m%d")) * 100


def remove_profile(profile):
    """Delete the save and state folders of a profile this script made, and of the numbered games the tool opened for it."""
    if not profile.startswith(PROFILE_PREFIX):
        raise ValueError("refusing to remove a profile this script did not make: " + profile)
    for root in (LOVE_SAVE_ROOT, STATE_ROOT):
        if root.is_dir():
            for path in root.iterdir():
                if path.name == profile or re.fullmatch(re.escape(profile) + r"-\d+", path.name):
                    shutil.rmtree(path, ignore_errors=True)


def warnings_files(profile):
    """The warnings.txt the game's logger kept in each of the profile's save folders."""
    if not LOVE_SAVE_ROOT.is_dir():
        return []
    return sorted(path / "warnings.txt" for path in LOVE_SAVE_ROOT.iterdir()
                  if re.fullmatch(re.escape(profile) + r"(-\d+)?", path.name) and (path / "warnings.txt").is_file())


def run_tool(checkout, profile, timeout, arguments, log_path):
    """Run panelAttackControl in the checkout on a profile of its own, keeping its output in log_path."""
    command = [sys.executable, str(TOOL), "--window=none", "--profile=" + profile, "--timeout=%d" % timeout] + arguments
    with open(log_path, "w") as log:
        log.write("$ (cd %s && %s)\n" % (shlex.quote(str(checkout)), shlex.join(command)))
        log.flush()
        completed = subprocess.run(command, cwd=str(checkout), stdout=log, stderr=subprocess.STDOUT,
                                   stdin=subprocess.DEVNULL)
    return completed.returncode, Path(log_path).read_text(errors="replace")


def keep_results(result, target):
    """Copy a command's results folder into the run's folder, returning where it went."""
    if result["results"].is_dir():
        shutil.copytree(result["results"], target, dirs_exist_ok=True)
    return target


def monkey_rerun(checkout, seed, minutes):
    return "%s --checkout=%s --runs=1 --seed=%d --minutes=%s --no-suite" % (
        shlex.quote(str(HERE / "exploreFailures.py")), shlex.quote(str(checkout)), seed, minutes)


def suite_rerun(checkout, command):
    return "cd %s && %s --window=none run %s" % (shlex.quote(str(checkout)), shlex.quote(str(TOOL)), command)


def check_command(result, kept, profile):
    """The problems one command's game log and warnings.txt show, from its kept results."""
    game_log = kept / "game.log"
    problems = logged_problems(game_log.read_text(errors="replace")) if game_log.is_file() else []
    for warnings in warnings_files(profile):
        shutil.copy(warnings, kept / ("warnings-%s.txt" % warnings.parent.name))
    return problems


def run_suite(checkout, run_folder, stamp):
    profile = PROFILE_PREFIX + stamp + "-suite"
    _, output = run_tool(checkout, profile, SUITE_TIMEOUT_SECONDS, ["suite", "verify/offline"], run_folder / "suite.log")
    failures = []
    try:
        for result in command_results(output):
            name = result["command"] or "suite"
            kept = keep_results(result, run_folder / "suite" / name.replace("/", "_"))
            problems = check_command(result, kept, profile)
            kind = failure_kind(result, problems)
            if kind:
                failures.append({"what": name, "kind": kind, "problems": problems[:5], "results": kept,
                                 "rerun": suite_rerun(checkout, name)})
    finally:
        remove_profile(profile)
    return failures


def run_monkey(checkout, run_folder, stamp, seed, minutes):
    profile = "%s%s-seed%d" % (PROFILE_PREFIX, stamp, seed)
    timeout = int(float(minutes) * 60) + MONKEY_GRACE_SECONDS
    arguments = ["run", "explore/monkey", "--seed=%d" % seed, "--minutes=%s" % minutes]
    log_path = run_folder / ("monkey-%d.log" % seed)
    _, output = run_tool(checkout, profile, timeout, arguments, log_path)
    try:
        results = command_results(output)
        if not results:
            return [{"what": "explore/monkey seed %d" % seed, "kind": "the tool reported no result", "problems": [],
                     "results": log_path, "rerun": monkey_rerun(checkout, seed, minutes)}]
        result = results[-1]
        kept = keep_results(result, run_folder / ("monkey-%d" % seed))
        problems = check_command(result, kept, profile)
        kind = failure_kind(result, problems)
    finally:
        remove_profile(profile)
    if not kind:
        return []
    return [{"what": "explore/monkey seed %d" % seed, "kind": kind, "problems": problems[:5], "results": kept,
             "rerun": monkey_rerun(checkout, seed, minutes)}]


def update_checkout(checkout, ref):
    """Move a checkout without local changes onto the latest ref, detached so no branch moves."""
    if subprocess.run(["git", "-C", str(checkout), "status", "--porcelain"], capture_output=True,
                      text=True, check=True).stdout.strip():
        raise SystemExit("%s has local changes; not updating it to %s" % (checkout, ref))
    remote, _, branch = ref.partition("/")
    subprocess.run(["git", "-C", str(checkout), "fetch", "--quiet", remote, branch], check=True)
    subprocess.run(["git", "-C", str(checkout), "checkout", "--quiet", "--detach", ref], check=True)


def summary_text(checkout, commit, failures, runs):
    lines = ["Panel Attack exploration of %s at %s" % (checkout, commit), ""]
    lines += ["ran: " + ", ".join(runs), ""]
    if not failures:
        lines.append("nothing failed")
    for failure in failures:
        lines += ["FAILED %s: %s" % (failure["what"], failure["kind"]),
                  "  results: %s" % failure["results"],
                  "  rerun:   %s" % failure["rerun"]]
        lines += ["  | " + line for line in failure["problems"]]
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--checkout", required=True, type=Path, help="the panel-game checkout to explore")
    parser.add_argument("--runs", type=int, default=3, help="how many explore/monkey runs, each on its own seed")
    parser.add_argument("--minutes", default="10", help="how long each explore/monkey run plays")
    parser.add_argument("--seed", type=int, help="the first run's seed; today's date gives one when left out")
    parser.add_argument("--no-suite", action="store_true", help="skip the verify/offline suite")
    parser.add_argument("--update", metavar="REMOTE/BRANCH", help="first move the checkout onto the latest of this ref")
    parser.add_argument("--results", type=Path, default=RESULTS_ROOT, help="where each run's folder goes")
    options = parser.parse_args(argv)

    checkout = options.checkout.resolve()
    if options.update:
        update_checkout(checkout, options.update)
    commit = subprocess.run(["git", "-C", str(checkout), "log", "-1", "--format=%h %s"], capture_output=True,
                            text=True).stdout.strip()
    now = datetime.datetime.now()
    first_seed = options.seed if options.seed is not None else date_seed(now)
    # the seed tells apart two runs started in the same second
    stamp = now.strftime("%Y%m%d-%H%M%S")
    run_folder = options.results / ("%s-seed%d" % (stamp, first_seed))
    run_folder.mkdir(parents=True)

    failures, runs = [], []
    if not options.no_suite:
        runs.append("suite verify/offline")
        failures += run_suite(checkout, run_folder, stamp)
    for seed in range(first_seed, first_seed + options.runs):
        runs.append("explore/monkey seed %d for %s minutes" % (seed, options.minutes))
        failures += run_monkey(checkout, run_folder, stamp, seed, options.minutes)

    summary = summary_text(checkout, commit, failures, runs)
    (run_folder / "summary.txt").write_text(summary)
    print(summary, end="")
    print("results %s" % run_folder)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
