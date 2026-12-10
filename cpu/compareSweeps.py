#!/usr/bin/env python3
"""Compare two CPU measurement runs game by game: a base and a candidate, usually two checkouts.

  compareSweeps.py challenge BASE CANDIDATE   two challengeSweep.py output folders (ledger.json), two folders holding
                                              several of them (a sweep played two difficulties at a time), or two
                                              cpu/challenge results folders or challenge.json files
  compareSweeps.py missions BASE CANDIDATE    two cpu/missions logs, or results folders holding command.log
  compareSweeps.py versus BASE CANDIDATE      two cpu/fingerprint logs, or results folders holding command.log

challenge pairs games by (difficulty, stage, seed) and prints how many played identically (the same md5 of the CPU's
confirmed inputs), then per difficulty: losses each side, the paired flips win->loss and loss->win and their net, the
mean GPM each side and its change, and the worst think frame each side. A loss here is any game not won: lost, tied or
timed out. Games only one side played are listed as missing.

missions pairs puzzles by name: solved each side, the puzzles fixed and broken, how many ended on the same frame with
the same remainder (identical as far as the log can tell), and the worst think frame each side.

versus pairs games by seed: identical fingerprints, results each side, flips, and the costs fingerprint prints.

Exit status: 0 whatever the comparison found, 2 when an input is missing or cannot be read. The verdict is the reader's.
"""

import argparse
import json
import re
import sys
from pathlib import Path


class Malformed(Exception):
    pass


def located(path, *names):
    """The file a path names: itself, or the first of names inside it when it is a folder."""
    path = Path(path)
    if path.is_file():
        return path
    for name in names:
        if (path / name).is_file():
            return path / name
    raise Malformed("%s holds none of %s" % (path, ", ".join(names)))


def mean(values):
    values = list(values)

    return sum(values) / len(values) if values else 0.0


# challenge


def challenge_files(path):
    """The ledgers or challenge.json files a side is read from: the file named, the one in the folder named, or every
    ledger in the folders under it, for a sweep played a pair of difficulties at a time into one folder each."""
    path = Path(path)
    if path.is_dir() and not any((path / name).is_file() for name in ("ledger.json", "challenge.json")):
        found = sorted(path.glob("**/ledger.json")) or sorted(path.glob("**/challenge*.json"))
        if found:
            return found

    return [located(path, "ledger.json", "challenge.json")]


def challenge_runs(path):
    """Every run of a side, by difficulty."""
    runs = {}
    for file in challenge_files(path):
        try:
            data = json.loads(file.read_text())
        except (OSError, ValueError) as error:
            raise Malformed("%s: %s" % (file, error))
        for run in [data] if "games" in data else list(data.values()):
            if not isinstance(run, dict) or "difficulty" not in run or not isinstance(run.get("games"), list):
                raise Malformed("%s: a run without a difficulty or games" % file)
            if run["difficulty"] in runs:
                raise Malformed("%s: difficulty %d is in two of its files" % (path, run["difficulty"]))
            runs[run["difficulty"]] = run

    return runs


def challenge_games(path):
    games = {}
    for difficulty, run in challenge_runs(path).items():
        for game in run["games"]:
            try:
                games[(difficulty, game["stage"], game["seed"])] = game
            except KeyError as error:
                raise Malformed("%s: a game without %s" % (path, error))
    if not games:
        raise Malformed("%s: no games" % path)

    return games


def lost(game):
    return game["outcome"] != "won"


def compare_challenge(base_path, candidate_path):
    base, candidate = challenge_games(base_path), challenge_games(candidate_path)
    shared = sorted(set(base) & set(candidate))
    hashed = [key for key in shared if base[key].get("inputs") and candidate[key].get("inputs")]
    identical = [key for key in hashed if base[key]["inputs"] == candidate[key]["inputs"]]
    print("challenge: %d games paired, %d identical play of %d hashed" % (len(shared), len(identical), len(hashed)))
    if len(hashed) < len(shared):
        print("  %d paired games carry no input hash (a run from before cpu/challenge recorded one)" % (len(shared) - len(hashed)))

    print("%-4s %6s %10s %10s %9s %9s %5s %9s %9s %7s %9s %9s %9s %9s" % (
        "diff", "games", "base lost", "cand lost", "win>loss", "loss>win", "net", "base gpm", "cand gpm", "d gpm",
        "base ms", "cand ms", "base s", "cand s"))
    totals = {"flipsDown": 0, "flipsUp": 0}
    for difficulty in sorted({key[0] for key in shared}):
        keys = [key for key in shared if key[0] == difficulty]
        down = [key for key in keys if not lost(base[key]) and lost(candidate[key])]
        up = [key for key in keys if lost(base[key]) and not lost(candidate[key])]
        totals["flipsDown"] += len(down)
        totals["flipsUp"] += len(up)
        base_gpm, candidate_gpm = mean(base[key]["gpm"] for key in keys), mean(candidate[key]["gpm"] for key in keys)
        print("d%-3d %6d %10d %10d %9d %9d %+5d %9.1f %9.1f %+7.2f %9.2f %9.2f %9.1f %9.1f" % (
            difficulty, len(keys), sum(lost(base[key]) for key in keys), sum(lost(candidate[key]) for key in keys),
            len(down), len(up), len(down) - len(up), base_gpm, candidate_gpm, candidate_gpm - base_gpm,
            max(base[key]["worstMillis"] for key in keys), max(candidate[key]["worstMillis"] for key in keys),
            sum(base[key].get("thinkSeconds", 0) for key in keys), sum(candidate[key].get("thinkSeconds", 0) for key in keys)))
        for key in down:
            print("     win->loss stage %d seed %d (%s)" % (key[1], key[2], candidate[key]["outcome"]))
        for key in up:
            print("     loss->win stage %d seed %d (base %s)" % (key[1], key[2], base[key]["outcome"]))
    print("flips: %d win->loss, %d loss->win, net %+d" % (totals["flipsDown"], totals["flipsUp"],
                                                       totals["flipsDown"] - totals["flipsUp"]))
    report_missing("game", ["d%d stage %d seed %d" % key for key in sorted(set(base) - set(candidate))],
                   ["d%d stage %d seed %d" % key for key in sorted(set(candidate) - set(base))])


def report_missing(kind, only_base, only_candidate):
    print("missing: %d %ss only in base, %d only in candidate" % (len(only_base), kind, len(only_candidate)))
    for name in only_base:
        print("  only in base: " + name)
    for name in only_candidate:
        print("  only in candidate: " + name)


# missions

MISSION = re.compile(r"^(solved|failed|timeout|\S+)\s+(\S+)\s+frames=(\d+)\s+garbage=(\d+)\s+panels=(\d+)\s+rows=(\d+)\s+"
                     r"think=([\d.]+)ms\s+worst=([\d.]+)ms")
MISSIONS_SUMMARY = re.compile(r"solved (\d+) of (\d+) missions")


def mission_results(path):
    log = located(path, "command.log")
    results, summary = {}, None
    for line in log.read_text(errors="replace").splitlines():
        found = MISSION.match(line)
        if found:
            reason, name, frames, garbage, panels, rows, think, worst = found.groups()
            results[name] = {"solved": reason == "solved", "reason": reason,
                             "end": (reason, int(frames), int(garbage), int(panels), int(rows)),
                             "think": float(think), "worst": float(worst)}
        total = MISSIONS_SUMMARY.search(line)
        if total:
            summary = (int(total.group(1)), int(total.group(2)))
    if not results:
        raise Malformed("%s: no mission lines" % log)
    if summary is None or summary[1] != len(results):
        print("warning: %s did not finish: %d puzzles played, summary %s" % (log, len(results), summary))

    return results


def compare_missions(base_path, candidate_path):
    base, candidate = mission_results(base_path), mission_results(candidate_path)
    shared = sorted(set(base) & set(candidate))
    fixed = [name for name in shared if not base[name]["solved"] and candidate[name]["solved"]]
    broken = [name for name in shared if base[name]["solved"] and not candidate[name]["solved"]]
    same = [name for name in shared if base[name]["end"] == candidate[name]["end"]]
    print("missions: %d paired; solved base %d, candidate %d" % (
        len(shared), sum(base[name]["solved"] for name in shared), sum(candidate[name]["solved"] for name in shared)))
    print("same end (reason, frames, garbage, panels, rows): %d of %d" % (len(same), len(shared)))
    print("fixed  %d: %s" % (len(fixed), " ".join(fixed)))
    print("broken %d: %s" % (len(broken), " ".join(broken)))
    print("worst frame: base %.1fms, candidate %.1fms; think: base %.1fs, candidate %.1fs" % (
        max(game["worst"] for game in base.values()), max(game["worst"] for game in candidate.values()),
        sum(game["think"] for game in base.values()) / 1000, sum(game["think"] for game in candidate.values()) / 1000))
    report_missing("puzzle", sorted(set(base) - set(candidate)), sorted(set(candidate) - set(base)))


# versus

VERSUS = re.compile(r"seed (\d+): (\w+) frames (\d+) inputs (\w+) think ([\d.]+)s worst ([\d.]+)ms passes (\S+) "
                    r"alloc (\d+)KB worst (\d+)KB retained (-?\d+)KB")


def versus_games(path):
    log = located(path, "command.log")
    games = {}
    for line in log.read_text(errors="replace").splitlines():
        found = VERSUS.search(line)
        if found:
            seed, result, frames, inputs, think, worst, passes, alloc, worst_alloc, retained = found.groups()
            games[int(seed)] = {"result": result, "play": (result, int(frames), inputs), "think": float(think),
                                "worst": float(worst), "passes": int(passes) if passes.isdigit() else 0,
                                "alloc": int(alloc), "worstAlloc": int(worst_alloc), "retained": int(retained)}
    if not games:
        raise Malformed("%s: no fingerprint lines" % log)

    return games


def compare_versus(base_path, candidate_path):
    base, candidate = versus_games(base_path), versus_games(candidate_path)
    shared = sorted(set(base) & set(candidate))
    changed = [seed for seed in shared if base[seed]["play"] != candidate[seed]["play"]]
    print("versus: %d games paired, %d identical play" % (len(shared), len(shared) - len(changed)))
    for seed in changed:
        print("  seed %d: %s -> %s" % (seed, base[seed]["play"], candidate[seed]["play"]))
    for side, games in (("base", base), ("candidate", candidate)):
        results = [games[seed]["result"] for seed in shared]
        print("%-9s win %d loss %d draw %d" % (side, results.count("win"), results.count("loss"), results.count("draw")))
    down = [seed for seed in shared if base[seed]["result"] == "win" and candidate[seed]["result"] != "win"]
    up = [seed for seed in shared if base[seed]["result"] != "win" and candidate[seed]["result"] == "win"]
    print("flips: %d win->not, %d not->win, net %+d" % (len(down), len(up), len(down) - len(up)))

    def row(name, before, after, unit):
        change = (after - before) / before * 100 if before else 0
        print("%-28s %14.1f %14.1f %-4s %+.1f%%" % (name, before, after, unit, change))

    def total(games, key):
        return sum(games[seed][key] for seed in shared)

    def most(games, key):
        return max(games[seed][key] for seed in shared)

    print("%-28s %14s %14s" % ("measure over paired games", "base", "candidate"))
    row("passes", total(base, "passes"), total(candidate, "passes"), "")
    row("allocated", total(base, "alloc") / 1024, total(candidate, "alloc") / 1024, "MB")
    row("worst frame allocated", most(base, "worstAlloc"), most(candidate, "worstAlloc"), "KB")
    row("most retained", most(base, "retained"), most(candidate, "retained"), "KB")
    row("think (wall clock)", total(base, "think"), total(candidate, "think"), "s")
    row("worst frame (wall clock)", most(base, "worst"), most(candidate, "worst"), "ms")
    report_missing("seed", [str(seed) for seed in sorted(set(base) - set(candidate))],
                   [str(seed) for seed in sorted(set(candidate) - set(base))])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("kind", choices=["challenge", "missions", "versus"])
    parser.add_argument("base")
    parser.add_argument("candidate")
    args = parser.parse_args()
    compare = {"challenge": compare_challenge, "missions": compare_missions, "versus": compare_versus}[args.kind]
    try:
        compare(args.base, args.candidate)
    except Malformed as error:
        print("compareSweeps: %s" % error, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
