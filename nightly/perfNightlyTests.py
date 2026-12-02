#!/usr/bin/env python3
"""Tests for perfNightly.py. Run with: python3 nightly/perfNightlyTests.py"""

import os
import sys
import tempfile
import json
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import perfNightly as nightly


def scenario(name, p99=1.0, p50=0.25, lua_after=40.0, top=None):
    return {
        "name": name,
        "kind": "headless",
        "updateMs": {"frames": 100, "p50": p50, "p99": p99, "max": p99 * 3, "mean": p99 / 3},
        "memoryMB": {"luaBefore": lua_after, "luaAfter": lua_after, "luaGrowth": 0.0, "footprintAfter": 300.0},
        "samples": 1000,
        "topFunctions": top or [],
        "vmStates": [],
    }


def run(*scenarios):
    return {"formatVersion": 1, "scenarios": list(scenarios)}


class RegressionTests(unittest.TestCase):
    def test_a_p99_rise_past_the_limit_is_a_regression(self):
        found = nightly.regressions(run(scenario("replay", p99=1.0)), run(scenario("replay", p99=1.25)))
        self.assertEqual([(r["scenario"], r["metric"]) for r in found], [("replay", "p99")])

    def test_a_p99_rise_within_the_limit_is_not(self):
        self.assertEqual(nightly.regressions(run(scenario("replay", p99=1.0)), run(scenario("replay", p99=1.19))), [])

    def test_a_p99_rise_below_the_noise_floor_is_not(self):
        tiny = nightly.UPDATE_FLOOR_MS / 2
        self.assertEqual(nightly.regressions(run(scenario("cpu", p99=tiny)), run(scenario("cpu", p99=tiny * 1.9))), [])

    def test_a_p50_rise_past_the_limit_is_a_regression_though_p99_fell(self):
        # what a busy wait added to Stack:run did to the replay: every frame slower, the slowest frames faster
        found = nightly.regressions(run(scenario("replay", p50=0.17, p99=1.08)), run(scenario("replay", p50=0.57, p99=0.78)))
        self.assertEqual([(r["scenario"], r["metric"]) for r in found], [("replay", "p50")])

    def test_a_p50_rise_within_the_limit_is_not(self):
        self.assertEqual(nightly.regressions(run(scenario("replay", p50=1.0)), run(scenario("replay", p50=1.19))), [])

    def test_a_p50_rise_below_the_noise_floor_is_not(self):
        tiny = nightly.UPDATE_FLOOR_MS / 2
        self.assertEqual(nightly.regressions(run(scenario("cpu", p50=tiny)), run(scenario("cpu", p50=tiny * 1.9))), [])

    def test_a_heap_rise_past_the_limit_is_a_regression(self):
        found = nightly.regressions(run(scenario("tour", lua_after=40.0)), run(scenario("tour", lua_after=44.5)))
        self.assertEqual([(r["scenario"], r["metric"]) for r in found], [("tour", "luaHeap")])

    def test_a_heap_rise_within_the_limit_is_not(self):
        self.assertEqual(nightly.regressions(run(scenario("tour", lua_after=40.0)), run(scenario("tour", lua_after=43.9))), [])

    def test_a_scenario_the_last_run_had_and_this_one_lacks_is_a_regression(self):
        found = nightly.regressions(run(scenario("replay"), scenario("tour")), run(scenario("replay")))
        self.assertEqual([(r["scenario"], r["metric"]) for r in found], [("tour", "missing")])

    def test_a_new_scenario_is_not_a_regression(self):
        self.assertEqual(nightly.regressions(run(scenario("replay")), run(scenario("replay"), scenario("tour"))), [])

    def test_the_limits_can_be_changed(self):
        found = nightly.regressions(run(scenario("replay", p99=1.0)), run(scenario("replay", p99=1.1)), p99_limit=0.05)
        self.assertEqual(len(found), 1)


class BestOfPassesTests(unittest.TestCase):
    def test_keeps_each_scenarios_pass_with_the_lowest_p99(self):
        first = run(scenario("replay", p99=1.0), scenario("tour", p99=3.0))
        second = run(scenario("replay", p99=1.4), scenario("tour", p99=2.0))
        merged = nightly.best_of_passes([first, second])
        self.assertEqual([(s["name"], s["updateMs"]["p99"]) for s in merged["scenarios"]], [("replay", 1.0), ("tour", 2.0)])

    def test_keeps_a_scenario_only_one_pass_measured(self):
        merged = nightly.best_of_passes([run(scenario("replay")), run(scenario("replay"), scenario("tour"))])
        self.assertEqual([s["name"] for s in merged["scenarios"]], ["replay", "tour"])

    def test_records_how_many_passes_it_merged(self):
        self.assertEqual(nightly.best_of_passes([run(scenario("replay")), run(scenario("replay"))])["passes"], 2)


class PassFailureTests(unittest.TestCase):
    def play_passes(self, outcomes):
        """Runs run_nightly with each pass of perf/frameTimes replaced by an outcome: True writes a result, False exits 1."""
        calls = iter(outcomes)

        def fake_run(command, **_):
            succeeded = next(calls)
            if succeeded:
                out = next(arg for arg in command if arg.startswith("--out="))[len("--out="):]
                Path(out).write_text(json.dumps(run(scenario("replay"))))
            return subprocess.CompletedProcess(command, 0 if succeeded else 1)

        with tempfile.TemporaryDirectory() as results:
            arguments = SimpleNamespace(checkout=".", results=results, update=None, passes=len(outcomes), timeout=60,
                                        notify=False)
            with mock.patch.object(nightly.subprocess, "run", side_effect=fake_run), \
                    mock.patch.object(nightly, "checkout_of", return_value={"commit": "abc"}):
                status = nightly.run_nightly(arguments)
            text = (Path(results) / nightly.LATEST_SUMMARY).read_text()
        return status, text

    def test_a_failed_pass_leaves_the_others_to_measure(self):
        status, text = self.play_passes([False, True])
        self.assertEqual(status, 0)
        self.assertIn("pass 1 of 2 failed", text)

    def test_the_run_fails_when_every_pass_does(self):
        status, text = self.play_passes([False, False])
        self.assertEqual(status, 2)
        self.assertIn("the run failed", text)


class RisingFunctionTests(unittest.TestCase):
    def test_lists_the_functions_whose_share_rose_most_first(self):
        previous = scenario("replay", top=[{"name": "a", "share": 0.3}, {"name": "b", "share": 0.2}])
        current = scenario("replay", top=[{"name": "b", "share": 0.4}, {"name": "c", "share": 0.1}, {"name": "a", "share": 0.3}])
        rows = nightly.rising_functions(previous, current)
        self.assertEqual([(row["name"], round(row["change"], 2)) for row in rows], [("b", 0.2), ("c", 0.1)])


class PreviousRunTests(unittest.TestCase):
    def test_finds_the_latest_earlier_run_with_a_result(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            for name, has_result in [("20261128-020000", True), ("20261129-020000", True), ("20261130-020000", False),
                                                             ("20261201-020000", True)]:
                (root / name).mkdir()
                if has_result:
                    (root / name / "perf.json").write_text("{}")
            self.assertEqual(nightly.previous_run(root, root / "20261201-020000"), root / "20261129-020000")

    def test_is_none_for_the_first_run(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            (root / "20261201-020000").mkdir()
            self.assertIsNone(nightly.previous_run(root, root / "20261201-020000"))


class SummaryTests(unittest.TestCase):
    def test_names_each_regression_and_the_functions_that_rose(self):
        previous = run(scenario("replay", p99=1.0, top=[{"name": "Stack.lua:run", "share": 0.1}]))
        current = run(scenario("replay", p99=2.0, top=[{"name": "Stack.lua:run", "share": 0.5}]))
        text = nightly.summary(previous, current, nightly.regressions(previous, current))
        self.assertIn("replay p99 1.000ms -> 2.000ms (+100%)", text)
        self.assertIn("Stack.lua:run", text)


if __name__ == "__main__":
    unittest.main()
