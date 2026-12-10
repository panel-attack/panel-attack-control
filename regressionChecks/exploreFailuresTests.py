#!/usr/bin/env python3
"""Tests for exploreFailures.py. Run with: python3 regressionChecks/exploreFailuresTests.py"""

import datetime
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import exploreFailures as explore  # noqa: E402

GAME_LOG = """12/01/26 20:19:09.100 INFO:loading characters
12/01/26 20:19:12.178  WARN:DebugShot has no pixels to read: the game has no window
12/01/26 20:19:13.500 ERROR:attempt to index a nil value
12/01/26 20:19:14.000  WARN:replay folder missing
a player named ERROR: says hi
FAILED crashed: client/src/Game.lua:12: boom
"""

TOOL_OUTPUT = """== verify/offline/bootScreen
-- passed in 2s, results /tmp/panel-verify/p-2/jobs/1
== verify/offline/fullscreen
FAILED on frame 263: fullscreen should be true
-- failed (exit 1): fullscreen should be true in 4s, results /tmp/panel-verify/p-2/jobs/2
-- suite: 1 of 2 passed
"""


class SaveFolderTests(unittest.TestCase):
    def test_reads_the_tools_save_and_state_folders_for_this_platform(self):
        self.assertEqual(explore.LOVE_SAVE_ROOT, explore.tool.LOVE_SAVE_ROOT)
        self.assertEqual(explore.STATE_ROOT, explore.tool.STATE_ROOT)


class LoggedProblemTests(unittest.TestCase):
    def test_finds_the_games_error_and_warn_lines_and_crashes_but_not_the_runtimes_own_warning(self):
        self.assertEqual(explore.logged_problems(GAME_LOG), [
            "12/01/26 20:19:13.500 ERROR:attempt to index a nil value",
            "12/01/26 20:19:14.000  WARN:replay folder missing",
            "FAILED crashed: client/src/Game.lua:12: boom",
        ])


class CommandResultTests(unittest.TestCase):
    def test_reads_each_suite_command_with_its_outcome_and_results(self):
        results = explore.command_results(TOOL_OUTPUT)
        self.assertEqual([(r["command"], r["passed"], r["status"], r["message"], r["results"]) for r in results], [
            ("verify/offline/bootScreen", True, 0, None, Path("/tmp/panel-verify/p-2/jobs/1")),
            ("verify/offline/fullscreen", False, 1, "fullscreen should be true", Path("/tmp/panel-verify/p-2/jobs/2")),
        ])

    def test_reads_a_failure_whose_message_runs_over_several_lines(self):
        output = ("-- failed (exit 1): crashed: client/src/scenes/EndlessGameScene.lua:16: boom\nstack traceback:\n"
                  "\t[C]: in function 'error'\n\t[love \"boot.lua\"]:515: in function <[love \"boot.lua\"]:470> in 36s, "
                  "results /tmp/panel-verify/p-2/jobs/4\n")
        result = explore.command_results(output)[0]
        self.assertEqual(result["status"], 1)
        self.assertTrue(result["message"].startswith("crashed: client/src/scenes/EndlessGameScene.lua:16: boom\nstack"))
        self.assertEqual(result["results"], Path("/tmp/panel-verify/p-2/jobs/4"))

    def test_a_lone_run_has_no_command_name(self):
        output = "-- failed (exit 137): the game used 9.0 GB of memory in 80s, results /tmp/x/jobs/3\n"
        self.assertEqual(explore.command_results(output)[0]["command"], None)
        self.assertEqual(explore.command_results(output)[0]["status"], 137)


class FailureKindTests(unittest.TestCase):
    def result(self, status, message=None):
        return {"passed": status == 0, "status": status, "message": message}

    def test_names_each_way_a_command_can_fail(self):
        self.assertEqual(explore.failure_kind(self.result(137, "used 9 GB"), []), "memory over the limit")
        self.assertEqual(explore.failure_kind(self.result(124, "timed out"), []), "hung: the game stopped running the command")
        self.assertEqual(explore.failure_kind(self.result(1, "crashed: boom\nstack traceback:"), []), "crash: crashed: boom")
        self.assertEqual(explore.failure_kind(self.result(1, "stuck"), []), "failed: stuck")
        self.assertEqual(explore.failure_kind(self.result(0), ["x ERROR:y"]), "logged 1 ERROR or WARN lines")
        self.assertIsNone(explore.failure_kind(self.result(0), []))

    def test_a_crash_line_in_the_log_is_a_crash_whatever_the_tool_said(self):
        self.assertEqual(explore.failure_kind(self.result(1, "the game closed while the command ran"),
                                              ["FAILED crashed: boom"]),
                         "crash: the game closed while the command ran")


class ProfileTests(unittest.TestCase):
    def test_removes_only_the_profiles_own_folders(self):
        with tempfile.TemporaryDirectory() as save, tempfile.TemporaryDirectory() as state:
            profile = explore.PROFILE_PREFIX + "20261201-seed1"
            for root in (Path(save), Path(state)):
                for name in (profile, profile + "-2", profile + "0", "panel-attack-testing-other"):
                    (root / name).mkdir()
            with mock.patch.object(explore, "LOVE_SAVE_ROOT", Path(save)), \
                    mock.patch.object(explore, "STATE_ROOT", Path(state)):
                explore.remove_profile(profile)
            for root in (Path(save), Path(state)):
                self.assertEqual(sorted(path.name for path in root.iterdir()),
                                 [profile + "0", "panel-attack-testing-other"])

    def test_refuses_a_profile_it_did_not_make(self):
        with self.assertRaises(ValueError):
            explore.remove_profile("Panel Attack")


class SeedTests(unittest.TestCase):
    def test_each_day_starts_from_its_own_date(self):
        self.assertEqual(explore.date_seed(datetime.datetime(2026, 12, 1, 3, 0)), 2026120100)


if __name__ == "__main__":
    unittest.main()
