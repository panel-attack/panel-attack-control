"""Every puzzle in the study in one line.

    python3 ../panel-attack-control/guides/puzzleGuide/inventory.py <studyJson> [name fragment]

For each puzzle: its number, what winning means, how many swaps the recorded solution spent, what it
scored, and the board it starts from.

Scores are in the game's shorthand: +n is a match of n panels, xn is the nth link of a chain, gn is
garbage panels cleared.
"""
import json
import sys


def summary(report):
    out = []
    for event in report.get("events", []):
        if event["kind"] != "match":
            continue
        piece = "x%d" % event["chainCounter"] if event["chainLink"] else "+%d" % event["comboSize"]
        if event["garbage"]:
            piece += "g%d" % event["garbage"]
        out.append(piece)
    return " ".join(out)


def board(report):
    """The starting board, empty rows dropped, bottom row last."""
    return " ".join(row for row in report.get("board", []) if set(row) != {"."})


def main():
    study = json.load(open(sys.argv[1]))
    fragment = sys.argv[2] if len(sys.argv) > 2 else None
    lastSet = None

    for report in study:
        if fragment and fragment not in report["set"]:
            continue
        if report["set"] != lastSet:
            print("\n=== " + report["set"])
            lastSet = report["set"]
        swaps = len([e for e in report.get("events", []) if e["kind"] == "swap"])
        goal = f'{report["moves"]} moves' if report.get("moves") else report["type"]
        print(f'{report["index"]:3d} {goal:8s} swaps={swaps:2d} | {summary(report)[:52]:52s} | {board(report)}')


if __name__ == "__main__":
    main()
