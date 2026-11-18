#!/usr/bin/env python3
"""Report the CPU code no game executed, from one or more cpu/coverage runs.

  coverageReport.py RUN [RUN ...] [--source=CHECKOUT] [--file=TEXT] [--summary]

Each RUN is a coverage.json or the results folder holding one; several are merged, so a mix can be collected in two
runs side by side. The source is read from the checkout (the current folder by default) to show each line, so run it
against the checkout the coverage was collected from.

Per file it prints the executable lines that ran out of those LuaJIT's bytecode can execute, then the functions never
entered (the outermost of nested ones), then the stretches of lines never run inside functions that did run.
Executable lines come from the bytecode itself, so blank lines, comments, a lone `end` or `else` and the rest of what
compiles to nothing are never counted. A line counts as run when its innermost block ran (cpu/coverage --help), so a
line after an early return in a block that ran, or the right side of an `and` never reached, is not listed.

  --file=TEXT   only files whose path contains TEXT
  --summary     only the per-file table and the totals

Exit status: 0 whatever the coverage, 2 when a run is missing or cannot be read.
"""

import argparse
import json
import re
import sys
from pathlib import Path

NAMED = [re.compile(r"function\s+([\w.:]+)\s*\("), re.compile(r"([\w.:\[\]\"]+)\s*=\s*function\b")]


def load(path):
    path = Path(path)
    if path.is_dir():
        path = path / "coverage.json"
    try:
        run = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        print("coverageReport: %s: %s" % (path, error), file=sys.stderr)
        sys.exit(2)
    if not isinstance(run.get("files"), dict):
        print("coverageReport: %s holds no files" % path, file=sys.stderr)
        sys.exit(2)

    return run


def merged(runs):
    files = {}
    for run in runs:
        for path, record in run["files"].items():
            into = files.setdefault(path, {"executable": set(), "hit": set(), "functions": set(), "entered": set()})
            into["executable"].update(record["executable"])
            into["hit"].update(record["hit"])
            into["functions"].update(tuple(function) for function in record["functions"])
            into["entered"].update(record["entered"])

    return files


def name_of(source, line):
    text = source[line - 1] if 0 < line <= len(source) else ""
    for pattern in NAMED:
        found = pattern.search(text)
        if found:
            return found.group(1)

    return "function at: " + text.strip()[:60]


def stretches(lines, executable):
    """Runs of lines with no executable line that ran between them, as (first, last, count)."""
    order = sorted(executable)
    position = {line: index for index, line in enumerate(order)}
    runs = []
    for line in sorted(lines):
        if runs and position[line] == position[runs[-1][1]] + 1:
            runs[-1] = (runs[-1][0], line, runs[-1][2] + 1)
        else:
            runs.append((line, line, 1))

    return runs


def report_file(path, record, source):
    functions = sorted(record["functions"])
    never_entered = [function for function in functions if function[0] not in record["entered"]]
    inside_dead = set()
    for first, last in never_entered:
        inside_dead.update(line for line in record["executable"] if first <= line <= last)
    unrun = record["executable"] - record["hit"] - inside_dead
    if not never_entered and not unrun:
        return
    print("\n%s" % path)
    outermost = [function for function in never_entered
                 if not any(other[0] < function[0] and function[1] <= other[1] for other in never_entered)]
    for first, last in outermost:
        print("  never entered  %5d-%-5d %s" % (first, last, name_of(source, first)))
    for first, last, count in stretches(unrun, record["executable"] - inside_dead):
        text = source[first - 1].strip() if first <= len(source) else ""
        print("  never run      %5d-%-5d %3d line%s  %s" % (first, last, count, "" if count == 1 else "s", text[:90]))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="+")
    parser.add_argument("--source", default=".", help="the checkout the coverage was collected from")
    parser.add_argument("--file", help="only files whose path contains this")
    parser.add_argument("--summary", action="store_true", help="only the table and totals")
    args = parser.parse_args()

    runs = [load(path) for path in args.runs]
    files = {path: record for path, record in merged(runs).items() if not args.file or args.file in path}
    if not files:
        print("coverageReport: no file matches", file=sys.stderr)
        sys.exit(2)
    print("%-72s %6s %6s %6s %9s %9s" % ("file", "lines", "ran", "%", "functions", "entered"))
    totals = [0, 0, 0, 0]
    for path in sorted(files):
        record = files[path]
        executable, hit = len(record["executable"]), len(record["hit"] & record["executable"])
        defined = len(record["functions"])
        entered = sum(function[0] in record["entered"] for function in record["functions"])
        totals = [totals[0] + executable, totals[1] + hit, totals[2] + defined, totals[3] + entered]
        print("%-72s %6d %6d %5.1f%% %9d %9d" % (path, executable, hit, hit / executable * 100 if executable else 100,
                                                 defined, entered))
    print("%-72s %6d %6d %5.1f%% %9d %9d" % ("total", totals[0], totals[1], totals[1] / max(1, totals[0]) * 100,
                                             totals[2], totals[3]))
    print("code no game executes: %d lines, %d functions never entered" % (totals[0] - totals[1], totals[2] - totals[3]))
    if args.summary:
        return
    for path in sorted(files):
        source_file = Path(args.source) / path
        source = source_file.read_text(errors="replace").splitlines() if source_file.is_file() else []
        report_file(path, files[path], source)


if __name__ == "__main__":
    main()
