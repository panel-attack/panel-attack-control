#!/usr/bin/env python3
"""Tests for panelAttackControl. Run with: python3 panelAttackControlTests.py"""

import fcntl
import itertools
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

TOOL = Path(__file__).resolve().parent / "panelAttackControl"
loader = importlib.machinery.SourceFileLoader("panelAttackControl", str(TOOL))
spec = importlib.util.spec_from_loader("panelAttackControl", loader)
tool = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
loader.exec_module(tool)

TEST_SCRIPT = """--- Runs the unit tests listed in testLauncher.lua.
--- Only failures are logged.
--- @arg filter  run only test files whose name contains this text
--- @flag debug  log at debug level
return function(bot) end
"""

OPEN_ENTRY_SCRIPT = """--- Open a main-menu entry
--- @required entry  The entry's localization key
--- @arg scene  The scene the entry opens
return function(bot) end
"""


class HeaderTests(unittest.TestCase):
    def test_description_lines_come_before_the_arguments(self):
        header = tool.parse_header(TEST_SCRIPT)
        self.assertEqual(header["description"], ["Runs the unit tests listed in testLauncher.lua.", "Only failures are logged."])

    def test_arguments_and_flags_are_read_with_their_help(self):
        header = tool.parse_header(TEST_SCRIPT)
        self.assertEqual(header["args"], [("filter", "arg", "run only test files whose name contains this text"),
                                          ("debug", "flag", "log at debug level")])

    def test_a_line_after_an_argument_continues_its_help(self):
        header = tool.parse_header("--- Does a thing.\n--- @arg out  where it goes, written\n---   whole at the end\n"
                                   "--- @flag quiet  log less\nreturn function(bot) end\n")
        self.assertEqual(header["description"], ["Does a thing."])
        self.assertEqual(header["args"], [("out", "arg", "where it goes, written whole at the end"),
                                          ("quiet", "flag", "log less")])

    def test_a_file_without_a_description_is_not_a_script(self):
        self.assertIsNone(tool.parse_header("-- Shares menu navigation.\nlocal menus = {}\n"))

    def test_the_header_ends_at_the_first_other_line(self):
        header = tool.parse_header("--- Does a thing.\nlocal x = 1\n--- @arg late  not part of the header\n")
        self.assertEqual(header["args"], [])


class ScriptArgumentTests(unittest.TestCase):
    def setUp(self):
        self.header = tool.parse_header(TEST_SCRIPT)

    def test_values_and_flags_become_script_arguments(self):
        self.assertEqual(tool.parse_script_args(self.header, ["--filter=Stack", "--debug"], "test"),
                         {"filter": "Stack", "debug": "true"})

    def test_an_unknown_argument_is_refused_with_the_help(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_script_args(self.header, ["--nope"], "test")
        self.assertIn("--nope", str(caught.exception))
        self.assertIn("--filter=VALUE", str(caught.exception))

    def test_an_argument_without_a_value_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_script_args(self.header, ["--filter"], "test")
        self.assertIn("--filter=VALUE", str(caught.exception))

    def test_a_flag_with_a_value_is_refused(self):
        with self.assertRaises(tool.ToolError):
            tool.parse_script_args(self.header, ["--debug=yes"], "test")

    def test_a_required_flag_is_read_from_the_header(self):
        header = tool.parse_header(OPEN_ENTRY_SCRIPT)
        self.assertEqual(header["args"][0], ("entry", "required", "The entry's localization key"))

    # the game takes seconds to open, so a missing flag has to be caught before that
    def test_a_missing_required_flag_is_refused_with_the_help(self):
        header = tool.parse_header(OPEN_ENTRY_SCRIPT)
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_script_args(header, [], "verify/openMenuEntry")
        self.assertIn("missing --entry=VALUE", str(caught.exception))
        self.assertIn("USAGE", str(caught.exception))

    def test_a_required_flag_that_is_given_is_passed_on(self):
        header = tool.parse_header(OPEN_ENTRY_SCRIPT)
        self.assertEqual(tool.parse_script_args(header, ["--entry=mm_options"], "verify/openMenuEntry"),
                         {"entry": "mm_options"})

    def test_help_shows_a_required_flag_in_the_usage(self):
        header = tool.parse_header(OPEN_ENTRY_SCRIPT)
        text = tool.game_command_help("verify/openMenuEntry", header)
        self.assertIn("  panelAttackControl verify/openMenuEntry --entry=VALUE [flags]", text)

    def test_a_value_without_its_flag_name_is_refused_with_the_help(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_script_args(self.header, ["mm_options"], "test")
        self.assertIn("unexpected argument mm_options", str(caught.exception))
        self.assertIn("USAGE", str(caught.exception))

    def test_a_second_script_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_script_args(self.header, ["verify/bootToMainMenu"], "test")
        self.assertIn("one command", str(caught.exception))



class TranslationBuildTests(unittest.TestCase):
    def test_the_index_names_each_shot_as_the_jpeg_the_build_stores(self):
        index = {"language": "FR", "canvas": {"width": 1280, "height": 720},
                 "shots": [{"file": "0001-MainMenuScene.png", "scene": "MainMenuScene", "uses": [{"key": "back", "how": "label"}]}]}
        built = tool.translation_build_index(index)
        self.assertEqual(built["shots"][0]["file"], "0001-MainMenuScene.jpg")
        self.assertEqual(built["shots"][0]["uses"], index["shots"][0]["uses"])
        self.assertEqual(index["shots"][0]["file"], "0001-MainMenuScene.png")

    def test_the_game_files_leave_out_the_tests(self):
        with mock.patch.object(tool.subprocess, "check_output",
                               return_value=b"main.lua\0client/src/Game.lua\0client/tests/GameTests.lua\0common/tests/x.lua\0"):
            self.assertEqual(tool.game_files(Path("/checkout")), ["main.lua", "client/src/Game.lua"])

    def test_a_missing_capture_is_refused_with_how_to_make_it(self):
        with tempfile.TemporaryDirectory() as state:
            (Path(state) / "profile" / "translations" / "EN").mkdir(parents=True)
            (Path(state) / "profile" / "translations" / "EN" / "index.json").write_text("{}")
            with mock.patch.object(tool, "STATE_ROOT", Path(state)):
                with self.assertRaisesRegex(tool.ToolError, "no capture of FR.*translations/capture"):
                    tool.translation_build(Path("/checkout"), "profile", ["--languages=FR"])

class TranslationCaptureProfileTests(unittest.TestCase):
    def capture(self, state, identity, modified):
        index = Path(state) / identity / "translations" / "EN" / "index.json"
        index.parent.mkdir(parents=True)
        index.write_text("{}")
        os.utime(index, (modified, modified))

    def test_the_newest_english_capture_among_the_branch_profile_and_its_numbered_ones_is_built(self):
        with tempfile.TemporaryDirectory() as state:
            self.capture(state, "panel-attack-testing-x", 100)
            self.capture(state, "panel-attack-testing-x-2", 200)
            self.capture(state, "panel-attack-testing-xy", 300)
            with mock.patch.object(tool, "STATE_ROOT", Path(state)):
                self.assertEqual(tool.translation_capture_identity("panel-attack-testing-x"), "panel-attack-testing-x-2")

    def test_without_a_capture_the_branch_profile_is_kept(self):
        with tempfile.TemporaryDirectory() as state:
            with mock.patch.object(tool, "STATE_ROOT", Path(state)):
                self.assertEqual(tool.translation_capture_identity("panel-attack-testing-x"), "panel-attack-testing-x")


class EnglishStepUsesTests(unittest.TestCase):
    """A key English shows at a step that another language's text can't be found in gets that language's shot of the step."""

    english_layout = 'UIElement 0,0 1280x720\n  Label 10,20 80x18 "Thu Jan 2"\n  Label 10,40 60x18 "Back"\n'
    japanese_layout = 'UIElement 0,0 1280x720\n  Label 10,22 50x18 "1月2日(木)"\n  Label 10,40 40x18 "戻る"\n'

    def indexes(self, japanese_scene="ReplayBrowserScene", japanese_uses=None):
        english = {"language": "EN", "shots": [
            {"file": "0005-ReplayBrowserScene.png", "scene": "ReplayBrowserScene", "step": 7,
             "uses": [{"key": "date_weekday_short_5", "how": "text", "rect": [10, 20, 80, 18]},
                      {"key": "back", "how": "label", "rect": [10, 40, 60, 18]}]}]}
        japanese = {"language": "JP", "shots": [
            {"file": "0004-%s.png" % japanese_scene, "scene": japanese_scene, "step": 7,
             "uses": japanese_uses if japanese_uses is not None else [{"key": "back", "how": "label", "rect": [10, 40, 40, 18]}]}]}
        return english, japanese

    def layouts(self, japanese_layout=None):
        texts = {"EN": self.english_layout, "JP": japanese_layout or self.japanese_layout}
        return lambda code, file: texts[code]

    def test_a_key_the_language_cant_be_matched_in_gets_its_shot_of_the_step_at_its_own_element(self):
        english, japanese = self.indexes()
        built = tool.add_english_step_uses(japanese, english, self.layouts())
        self.assertIn({"key": "date_weekday_short_5", "how": "step", "rect": [10, 22, 50, 18]}, built["shots"][0]["uses"])
        self.assertEqual(len(japanese["shots"][0]["uses"]), 1)

    def test_a_layout_of_another_shape_gives_the_key_no_rect(self):
        english, japanese = self.indexes()
        built = tool.add_english_step_uses(japanese, english, self.layouts('UIElement 0,0 1280x720\n  Button 0,0 9x9\n'))
        self.assertIn({"key": "date_weekday_short_5", "how": "step"}, built["shots"][0]["uses"])

    def test_a_key_the_language_shows_at_the_step_is_not_added_again(self):
        english, japanese = self.indexes()
        built = tool.add_english_step_uses(japanese, english, self.layouts())
        self.assertEqual([use["key"] for use in built["shots"][0]["uses"]].count("back"), 1)

    def test_a_step_on_another_scene_is_not_matched(self):
        english, japanese = self.indexes(japanese_scene="MainMenuScene")
        built = tool.add_english_step_uses(japanese, english, self.layouts())
        self.assertEqual([use["key"] for use in built["shots"][0]["uses"]], ["back"])


class HelpFlagTests(unittest.TestCase):
    def test_help_after_a_command_asks_for_that_command(self):
        self.assertEqual(tool.requested_help("launch", ["--help"]), "launch")

    def test_help_after_an_in_game_command_asks_for_it_rather_than_run(self):
        self.assertEqual(tool.requested_help("run", ["--queue", "test", "--help"]), "test")

    def test_help_after_run_alone_asks_for_run(self):
        self.assertEqual(tool.requested_help("run", ["--help"]), "run")

    def test_a_short_help_flag_works_too(self):
        self.assertEqual(tool.requested_help("queue", ["-h"]), "queue")

    def test_without_a_help_flag_nothing_is_asked(self):
        self.assertIsNone(tool.requested_help("run", ["test", "--filter=Stack"]))


class RunCommandTests(unittest.TestCase):
    def test_options_before_the_script_belong_to_the_tool(self):
        self.assertEqual(tool.parse_run(["--queue", "test", "--filter=Stack"]), (True, "test", ["--filter=Stack"]))

    def test_a_run_opens_its_own_game_by_default(self):
        self.assertEqual(tool.parse_run(["test"]), (False, "test", []))

    def test_a_run_needs_a_script(self):
        with self.assertRaises(tool.ToolError):
            tool.parse_run(["--queue"])

    def test_an_unknown_tool_option_is_refused(self):
        with self.assertRaises(tool.ToolError):
            tool.parse_run(["--parallel", "test"])


class ScriptFolderTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.scripts = self.root / "scripts"
        (self.scripts / "verify").mkdir(parents=True)
        (self.scripts / "test.lua").write_text(TEST_SCRIPT)
        (self.scripts / "verify" / "vsSelfMatch.lua").write_text("--- Starts a Vs Self match.\nreturn function(bot) end\n")
        (self.scripts / "verify" / "menus.lua").write_text("-- Shares menu navigation.\nreturn {}\n")

    def test_a_name_resolves_inside_the_scripts_folder(self):
        self.assertEqual(tool.resolve_script("verify/vsSelfMatch", self.scripts),
                         self.scripts / "verify" / "vsSelfMatch.lua")

    # every command lives in the tool's own scripts folder, so no checkout can add or replace one
    def test_a_lua_path_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.resolve_script("test.lua", self.scripts)
        self.assertIn("no command test.lua", str(caught.exception))

    def test_a_command_reaches_the_game_through_the_runtime_mount(self):
        self.assertEqual(tool.game_script_path("verify/vsSelfMatch"),
                         "tools/panelAttackControlRuntime/scripts/verify/vsSelfMatch.lua")

    def test_a_helper_is_refused_as_not_a_command(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.load_script("verify/menus", self.scripts)
        self.assertIn("verify/menus is not a command", str(caught.exception))

    def test_a_command_that_does_not_run_in_a_game_cannot_be_run(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.load_script("launch", self.scripts)
        self.assertIn("use: panelAttackControl launch", str(caught.exception))

    def test_every_command_has_help(self):
        for name in tool.COMMANDS:
            text = tool.command_help(name, self.scripts)
            self.assertIn("USAGE\n  panelAttackControl %s" % name, text)

    def test_help_for_an_in_game_command_lists_its_flags(self):
        text = tool.command_help("test", self.scripts)
        self.assertIn("FLAGS\n  --debug", text)
        self.assertIn("--filter=VALUE", text)
        self.assertIn("  panelAttackControl test [flags]", text)

    # a command's page is already the "more", and its flags are one list whatever they apply to
    def test_a_command_page_lists_help_with_its_flags_and_points_nowhere_else(self):
        for name in list(tool.COMMANDS) + ["test", "verify/vsSelfMatch"]:
            text = tool.command_help(name, self.scripts)
            self.assertNotIn("LEARN MORE", text)
            self.assertNotIn("INHERITED", text)
            self.assertIn("  --help", text.split("FLAGS\n", 1)[1])

    def test_the_overview_groups_the_commands(self):
        text = tool.overview_help(self.scripts)
        self.assertIn("CORE COMMANDS\n  help ", text)
        self.assertIn("IN-GAME COMMANDS\n  test ", text)
        self.assertNotIn("test:", text)
        self.assertIn("Runs the unit tests listed in testLauncher.lua", text)

    def test_help_for_an_unknown_command_names_the_list(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.command_help("nope", self.scripts)
        self.assertIn("list", str(caught.exception))

    def test_the_command_list_has_every_command(self):
        names = [name for name, _ in tool.list_commands(self.scripts)]
        self.assertEqual(names, list(tool.COMMANDS) + ["test", "verify/vsSelfMatch"])

    def test_a_missing_script_names_the_list_command(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.resolve_script("nope", self.scripts)
        self.assertIn("list", str(caught.exception))

    def test_a_script_name_as_the_command_runs_that_script(self):
        self.assertEqual(tool.parse_command(["test", "--filter=Stack"], self.scripts),
                         ("run", ["test", "--filter=Stack"]))

    def test_a_command_keeps_its_arguments(self):
        self.assertEqual(tool.parse_command(["run", "--queue", "test"], self.scripts),
                         ("run", ["--queue", "test"]))

    def test_a_command_that_is_not_a_script_names_both_lists(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_command(["nope"], self.scripts)
        self.assertIn("list", str(caught.exception))

    def test_listing_shows_scripts_but_not_helpers(self):
        self.assertEqual(tool.list_scripts(self.scripts), [("test", "Runs the unit tests listed in testLauncher.lua."),
                                                           ("verify/vsSelfMatch", "Starts a Vs Self match.")])


class SuiteTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.scripts = self.root / "scripts"
        offline = self.scripts / "verify" / "offline"
        offline.mkdir(parents=True)
        (offline / "puzzle.lua").write_text("--- Plays a puzzle.\nreturn function(bot) end\n")
        (offline / "endless.lua").write_text("--- Plays endless.\nreturn function(bot) end\n")
        (offline / "flows.lua").write_text("-- Shares flows.\nreturn {}\n")
        (self.scripts / "verify" / "vsSelfMatch.lua").write_text("--- Starts a Vs Self match.\nreturn function(bot) end\n")

    def test_a_suite_is_every_command_in_the_folder_in_order(self):
        self.assertEqual(tool.suite_commands("verify/offline", self.scripts),
                         ["verify/offline/endless", "verify/offline/puzzle"])

    def test_a_folder_without_commands_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.suite_commands("verify/nothing", self.scripts)
        self.assertIn("verify/nothing", str(caught.exception))

    # one broken feature must not hide the state of every feature after it
    def test_every_command_runs_even_after_one_fails(self):
        ran = []

        def run_one(name):
            ran.append(name)
            return 1 if name.endswith("endless") else 0

        statuses = tool.run_suite(["verify/offline/endless", "verify/offline/puzzle"], run_one)
        self.assertEqual(ran, ["verify/offline/endless", "verify/offline/puzzle"])
        self.assertEqual([status for _, status, _ in statuses], [1, 0])

    def test_the_report_lists_each_command_and_fails_when_one_did(self):
        text, status = tool.suite_report([("verify/offline/endless", 1, 12.0), ("verify/offline/puzzle", 0, 3.4)])
        self.assertIn("verify/offline/endless", text)
        self.assertIn("failed", text)
        self.assertIn("1 of 2 passed", text)
        self.assertEqual(status, 1)

    def test_the_report_passes_when_every_command_did(self):
        _, status = tool.suite_report([("verify/offline/puzzle", 0, 3.4)])
        self.assertEqual(status, 0)


def make_checkout(branch="active/someFeature"):
    """A git repository with a main.lua, standing in for a Panel Attack checkout."""
    checkout = Path(tempfile.mkdtemp()).resolve()
    subprocess.run(["git", "init", "-q", "-b", branch, str(checkout)], check=True)
    subprocess.run(["git", "-C", str(checkout), "-c", "user.name=test", "-c", "user.email=test@example.com",
                    "commit", "-q", "--allow-empty", "-m", "start"], check=True)
    (checkout / "main.lua").write_text("")
    (checkout / "client").mkdir()

    return checkout


class GameRootTests(unittest.TestCase):
    def test_a_folder_inside_a_checkout_finds_the_checkout(self):
        checkout = make_checkout()
        self.assertEqual(tool.game_root(checkout / "client"), checkout)

    def test_a_folder_outside_any_repository_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.game_root(Path(tempfile.mkdtemp()))
        self.assertIn("inside a Panel Attack checkout", str(caught.exception))

    def test_a_repository_without_the_game_is_refused(self):
        checkout = make_checkout()
        (checkout / "main.lua").unlink()
        with self.assertRaises(tool.ToolError):
            tool.game_root(checkout)

    def test_the_profile_is_named_after_the_checkouts_branch(self):
        self.assertEqual(tool.default_identity(make_checkout("active/some.feature")),
                         "panel-attack-testing-active-some-feature")


class DiagnosticsTests(unittest.TestCase):
    def test_comments_and_trailing_commas_are_dropped_but_slashes_in_strings_kept(self):
        text = '{\n  "url": "https://example.com", // a comment\n  "list": ["a",],\n}'
        self.assertEqual(tool.read_jsonc(text), {"url": "https://example.com", "list": ["a"]})

    def test_the_runtime_is_mounted_into_a_copy_of_the_checkouts_layout(self):
        checkout = make_checkout()
        (checkout / "tools" / "lint").mkdir(parents=True)
        (checkout / ".claude").mkdir()
        (checkout / ".luarc.json").write_text("{}")
        workspace = Path(tempfile.mkdtemp())
        tool.mount_runtime_into_checkout_layout(checkout, workspace)
        self.assertEqual(sorted(entry.name for entry in workspace.iterdir()), [".claude", ".git", "client", "main.lua", "tools"])
        self.assertEqual((workspace / "client").resolve(), checkout / "client")
        self.assertEqual((workspace / "tools" / "lint").resolve(), checkout / "tools" / "lint")
        self.assertEqual((workspace / "tools" / "panelAttackControlRuntime").resolve(), tool.RUNTIME.resolve())

    def test_a_checkout_without_tools_gets_the_runtime_mounted_all_the_same(self):
        checkout = make_checkout()
        workspace = Path(tempfile.mkdtemp())
        tool.mount_runtime_into_checkout_layout(checkout, workspace)
        self.assertEqual((workspace / "tools" / "panelAttackControlRuntime").resolve(), tool.RUNTIME.resolve())

    def test_the_runtime_is_checked_with_the_games_own_settings(self):
        checkout = make_checkout()
        (checkout / ".luarc.json").write_text('{"workspace.ignoreDir": ["updater"], "runtime.plugin": "common/plugin.lua",'
                                              ' "workspace.library": [".vscode/love2d-12/library"]}')
        config = tool.runtime_diagnostics_config(checkout, without_cpu=False)
        self.assertEqual(config["workspace.library"], [".vscode/love2d-12/library"])
        self.assertEqual(config["runtime.plugin"], "common/plugin.lua")
        self.assertEqual(config["workspace.ignoreDir"], ["updater", "tools/panelAttackControlRuntime/scripts/scratch"])

    def test_the_runtime_check_can_leave_out_the_cpu_folders(self):
        checkout = make_checkout()
        (checkout / ".luarc.json").write_text("{}")
        config = tool.runtime_diagnostics_config(checkout, without_cpu=True)
        self.assertEqual(config["workspace.ignoreDir"], ["tools/panelAttackControlRuntime/scripts/scratch",
                                                         "tools/panelAttackControlRuntime/cpu",
                                                         "tools/panelAttackControlRuntime/scripts/cpu"])

    def test_the_runtime_check_reports_only_the_runtimes_problems(self):
        workspace = Path("/work")
        problem = {"range": {"start": {"line": 0, "character": 0}}, "severity": 2, "message": "m", "code": "c"}
        results = {"file:///work/client/a.lua": [problem],
                   "file:///work/tools/panelAttackControlRuntime/b.lua": [problem]}
        self.assertEqual(tool.select_runtime_results(results, workspace),
                         {"file:///work/tools/panelAttackControlRuntime/b.lua": [problem]})

    def test_each_problem_is_one_line_relative_to_the_checkout(self):
        checkout = Path("/repo")
        results = {"file:///repo/client/a.lua": [{"range": {"start": {"line": 4, "character": 2}}, "severity": 2,
                                                   "message": "Unused local `x`.\nmore", "code": "unused-local"}]}
        self.assertEqual(tool.diagnostic_lines(results, checkout),
                         ["client/a.lua:5:3 [Warning] Unused local `x`. more (unused-local)"])


class GameProcessTests(unittest.TestCase):
    def setUp(self):
        self.state = Path(tempfile.mkdtemp())
        self.saves = Path(tempfile.mkdtemp())
        self.saved = tool.STATE_ROOT, tool.LOVE_SAVE_ROOT
        tool.STATE_ROOT, tool.LOVE_SAVE_ROOT = self.state, self.saves
        self.checkout = make_checkout()

    def tearDown(self):
        tool.STATE_ROOT, tool.LOVE_SAVE_ROOT = self.saved

    def open_game(self, release=False, front=False):
        instance = tool.Instance("panel-attack-testing-x", None, None, self.checkout, release=release, front=front)
        with mock.patch.object(tool.subprocess, "Popen") as popen, mock.patch.object(tool, "started_at", return_value="now"):
            popen.return_value.pid = 1
            instance.open_game()

        return popen.call_args

    def control_of(self, call):
        return json.loads(Path(call.kwargs["env"][tool.RUN_ENVIRONMENT]).read_text())

    def test_a_game_is_a_debug_build(self):
        self.assertTrue(self.control_of(self.open_game())["debug"])

    def test_a_release_game_is_not_a_debug_build(self):
        self.assertFalse(self.control_of(self.open_game(release=True))["debug"])

    def test_a_game_opens_behind_the_other_windows_without_becoming_the_active_app(self):
        call = self.open_game()
        self.assertTrue(self.control_of(call)["behind"])
        self.assertEqual(call.kwargs["env"]["SDL_MAC_BACKGROUND_APP"], "1")

    def test_a_game_in_front_is_left_to_become_the_active_app(self):
        with mock.patch.dict(tool.os.environ):
            tool.os.environ.pop("SDL_MAC_BACKGROUND_APP", None)
            call = self.open_game(front=True)
        self.assertFalse(self.control_of(call)["behind"])
        self.assertNotIn("SDL_MAC_BACKGROUND_APP", call.kwargs["env"])

    # a command would otherwise run in a game that is the other kind of build than it asked for
    def test_an_open_game_of_the_other_build_is_refused(self):
        self.open_game()
        instance = tool.Instance("panel-attack-testing-x", None, None, self.checkout, release=True)
        with mock.patch.object(tool, "started_at", return_value="now"):
            with self.assertRaises(tool.ToolError) as raised:
                instance.open_game()
        self.assertIn("close", str(raised.exception))

    def test_the_game_starts_the_tools_own_runtime(self):
        command = self.open_game().args[0]
        self.assertEqual(command[1], str(Path(tool.__file__).resolve().parent / "panelAttackControlRuntime"))

    def test_the_game_runs_in_the_checkout(self):
        self.assertEqual(self.open_game().kwargs["cwd"], str(self.checkout))

    def test_a_sibling_game_runs_in_the_same_checkout(self):
        sibling, lock = tool.Instance("panel-attack-testing-x", None, None, self.checkout).reserve_sibling()
        lock.close()
        self.assertEqual(sibling.root, self.checkout)


class OutsideCheckoutTests(unittest.TestCase):
    def run_tool(self, *args):
        return subprocess.run([sys.executable, str(TOOL)] + list(args), cwd=tempfile.mkdtemp(),
                              capture_output=True, text=True)

    def test_listing_the_commands_works_anywhere(self):
        self.assertEqual(self.run_tool("list").returncode, 0)

    def test_a_game_command_outside_a_checkout_is_refused(self):
        result = self.run_tool("queue")
        self.assertEqual(result.returncode, 2)
        self.assertIn("inside a Panel Attack checkout", result.stderr)


class ToolOptionTests(unittest.TestCase):
    def test_a_profile_names_the_save_profile(self):
        identity, _, _, _, _, _, rest = tool.parse_tool_options(["--profile=panel-attack-testing-x", "list"])
        self.assertEqual(identity, "panel-attack-testing-x")
        self.assertEqual(rest, ["list"])

    # the help is for people running commands, who need neither how the tool is built nor its internal names
    def test_the_help_does_not_describe_how_the_tool_works_inside(self):
        texts = [tool.overview_help()] + [tool.command_help(name) for name in tool.COMMANDS]
        for text in texts:
            for word in ("identity", "job", "script", "Lua", "LÖVE", "love", "function(bot)", "---", "/tmp"):
                self.assertNotIn(word, text)

    def test_there_is_no_timeout_unless_one_is_given(self):
        _, _, timeout, _, _, _, _ = tool.parse_tool_options(["run", "test"])
        self.assertIsNone(timeout)

    def test_a_timeout_is_read_in_seconds(self):
        _, _, timeout, _, _, _, rest = tool.parse_tool_options(["--timeout=30", "run", "test"])
        self.assertEqual(timeout, 30)
        self.assertEqual(rest, ["run", "test"])

    def test_a_timeout_that_is_not_a_number_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_tool_options(["--timeout=soon", "list"])
        self.assertIn("--timeout", str(caught.exception))

    def test_a_scale_that_is_not_a_number_is_refused(self):
        with self.assertRaises(tool.ToolError) as caught:
            tool.parse_tool_options(["--scale=big", "list"])
        self.assertIn("--scale", str(caught.exception))

    def test_a_scale_sizes_the_window_from_the_canvas(self):
        _, window, _, _, _, _, _ = tool.parse_tool_options(["--scale=0.5", "list"])
        self.assertEqual(window, "640x360@0,0")

    def test_a_game_can_be_opened_with_no_window(self):
        _, window, _, _, _, _, _ = tool.parse_tool_options(["--window=none", "list"])
        self.assertEqual(window, "none")

    def test_games_are_silent_unless_sound_is_asked_for(self):
        _, _, _, sound, _, _, _ = tool.parse_tool_options(["launch"])
        self.assertFalse(sound)

    def test_games_are_debug_builds_unless_release_is_asked_for(self):
        _, _, _, _, release, _, _ = tool.parse_tool_options(["launch"])
        self.assertFalse(release)

    def test_release_runs_a_game_as_a_release_build(self):
        _, _, _, _, release, _, rest = tool.parse_tool_options(["--release", "launch"])
        self.assertTrue(release)
        self.assertEqual(rest, ["launch"])

    def test_sound_keeps_a_game_audible(self):
        _, _, _, sound, _, _, rest = tool.parse_tool_options(["--sound", "launch"])
        self.assertTrue(sound)
        self.assertEqual(rest, ["launch"])


    def test_a_window_can_fill_the_screen(self):
        _, window, _, _, _, _, _ = tool.parse_tool_options(["--window=fit", "list"])
        self.assertEqual(window, "fit")

    def test_the_debugger_fills_the_screen_unless_told_otherwise(self):
        self.assertEqual(tool.default_window(None, ["cpu/debugger", "--cpu=StateBasedCPU"]), "fit")

    def test_an_asked_for_window_is_kept_for_the_debugger(self):
        self.assertEqual(tool.default_window("800x600", ["cpu/debugger"]), "800x600")

    def test_other_commands_keep_the_default_window(self):
        self.assertIsNone(tool.default_window(None, ["test"]))

    def test_front_is_read(self):
        _, _, _, _, _, front, rest = tool.parse_tool_options(["--front", "test"])
        self.assertTrue(front)
        self.assertEqual(rest, ["test"])

    def test_a_game_opened_for_a_person_is_in_front(self):
        self.assertTrue(tool.opens_in_front(False, ["launch"]))
        self.assertTrue(tool.opens_in_front(False, ["run", "--queue", "cpu/watch", "--cpu=StateBasedCPU"]))

    def test_other_commands_open_behind_unless_front_is_asked_for(self):
        self.assertFalse(tool.opens_in_front(False, ["run", "test"]))
        self.assertTrue(tool.opens_in_front(True, ["run", "test"]))


class SeedTests(unittest.TestCase):
    def setUp(self):
        self.saves = Path(tempfile.mkdtemp())
        self.saved_root, self.saved_player = tool.LOVE_SAVE_ROOT, tool.PLAYER_SAVE_DIR
        tool.LOVE_SAVE_ROOT = self.saves
        self.player = Path(tempfile.mkdtemp())
        tool.PLAYER_SAVE_DIR = self.player
        (self.player / "conf.json").write_text(json.dumps({"panels": "pacci", "master_volume": 80, "theme": "mine"}))
        (self.player / "keysV3.json").write_text("player keys")

    def tearDown(self):
        tool.LOVE_SAVE_ROOT, tool.PLAYER_SAVE_DIR = self.saved_root, self.saved_player

    def add_player_panels(self, folder, panel_id, image="art"):
        panels = self.player / "panels" / folder
        panels.mkdir(parents=True, exist_ok=True)
        (panels / "config.json").write_text(json.dumps({"id": panel_id}))
        (panels / "panel-1@2x.png").write_text(image)

    def seed(self, identity="panel-attack-testing-x", sound=False):
        instance = tool.Instance(identity, None, None, sound=sound)
        instance.seed_save_dir()
        return instance.save_dir

    def test_a_new_profile_skips_first_run_setup_and_is_silent(self):
        settings = json.loads((self.seed() / "conf.json").read_text())
        self.assertEqual(settings["language_code"], "EN")
        self.assertEqual(settings["master_volume"], 0)
        self.assertFalse(settings["maximizeOnStartup"])

    def test_a_profile_seeded_with_sound_plays_at_the_players_volume(self):
        settings = json.loads((self.seed(sound=True) / "conf.json").read_text())
        self.assertEqual(settings["master_volume"], 80)

    def test_a_profile_takes_the_players_panels_but_not_their_other_settings(self):
        settings = json.loads((self.seed() / "conf.json").read_text())
        self.assertEqual(settings["panels"], "pacci")
        self.assertNotIn("theme", settings)

    def test_a_profile_takes_the_players_chosen_panel_set_from_wherever_it_is_filed(self):
        self.add_player_panels("someone/pacci simple", "pacci")
        self.add_player_panels("other", "other")
        panels = self.seed() / "panels"
        self.assertEqual((panels / "pacci simple" / "panel-1@2x.png").read_text(), "art")
        self.assertFalse((panels / "other").exists())

    def test_a_panel_set_the_player_disabled_is_not_the_one_taken(self):
        self.add_player_panels("__backup/pacci", "pacci", image="old art")
        self.add_player_panels("mine/pacci", "pacci")
        self.assertEqual((self.seed() / "panels" / "pacci" / "panel-1@2x.png").read_text(), "art")

    def test_a_panel_set_the_player_changed_since_the_last_seed_is_taken_again(self):
        self.add_player_panels("pacci", "pacci")
        self.seed()
        self.add_player_panels("pacci", "pacci", image="new art")
        self.assertEqual((self.seed() / "panels" / "pacci" / "panel-1@2x.png").read_text(), "new art")

    def test_the_players_latest_controller_bindings_replace_the_profiles(self):
        save_dir = self.saves / "panel-attack-testing-x"
        save_dir.mkdir()
        (save_dir / "keysV3.json").write_text("profile keys")
        self.seed()
        self.assertEqual((save_dir / "keysV3.json").read_text(), "player keys")

    def test_a_profile_plays_on_the_default_keyboards_with_the_players_controllers(self):
        pad = {"Swap1": "03008fe54c05:1:2", "Up": "03008fe54c05:1:12"}
        (self.player / "keysV3.json").write_text(json.dumps([{"Swap1": "j", "Up": "w"}, pad]))
        keys = json.loads((self.seed() / "keysV3.json").read_text())
        self.assertEqual(keys, tool.DEFAULT_KEYBOARDS + [pad])

    def test_the_players_own_profile_is_left_alone(self):
        player_profile = self.saves / tool.PLAYER_IDENTITY
        player_profile.mkdir()
        (player_profile / "conf.json").write_text(json.dumps({"master_volume": 80}))
        self.seed(tool.PLAYER_IDENTITY)
        settings = json.loads((player_profile / "conf.json").read_text())
        self.assertEqual(settings["master_volume"], 80)


class LogTests(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())

    def test_the_tail_returns_only_lines_written_since_the_last_read(self):
        log = self.dir / "script.log"
        tail = tool.LogTail(log)
        self.assertEqual(tail.read_new(), [])
        log.write_text("one\ntwo\n")
        self.assertEqual(tail.read_new(), ["one", "two"])
        with open(log, "a") as handle:
            handle.write("three\npart")
        self.assertEqual(tail.read_new(), ["three"])
        with open(log, "a") as handle:
            handle.write("ial\n")
        self.assertEqual(tail.read_new(), ["partial"])

    def test_a_queue_job_keeps_only_the_game_log_written_while_it_ran(self):
        game_log = self.dir / "game.log"
        game_log.write_text("before the job\n")
        start = game_log.stat().st_size
        with open(game_log, "a") as handle:
            handle.write("during the job\n")
        tool.copy_log_since(game_log, start, self.dir / "job.log")
        self.assertEqual((self.dir / "job.log").read_text(), "during the job\n")

    # a script can be taken and finish between two polls, so the tool never sees it claimed
    def test_a_queue_job_that_finished_between_polls_still_gets_its_game_log(self):
        saved_root = tool.STATE_ROOT
        tool.STATE_ROOT = self.dir
        try:
            instance = tool.Instance("panel-attack-testing-x", None, None)
            game_log = self.dir / "shared-game.log"
            game_log.write_text("an earlier job\n")
            log_start = (str(game_log), game_log.stat().st_size)
            with open(game_log, "a") as handle:
                handle.write("this job\n")
            job_dir = instance.jobs_dir / "1"
            job_dir.mkdir(parents=True)
            (job_dir / "job.json").write_text("{}")
            (job_dir / "result.json").write_text(json.dumps({"status": 0, "frames": 1}))
            instance.wait_for_job("1", tool.LogTail(job_dir / "script.log"), log_start)
            self.assertEqual((job_dir / "game.log").read_text(), "this job\n")
        finally:
            tool.STATE_ROOT = saved_root


class MemoryLimitTests(unittest.TestCase):
    def setUp(self):
        self.state = Path(tempfile.mkdtemp())
        self.saved_root = tool.STATE_ROOT
        tool.STATE_ROOT = self.state
        self.instance = tool.Instance("panel-attack-testing-x", None, None)
        self.job_dir = self.instance.jobs_dir / "1"
        self.job_dir.mkdir(parents=True)
        (self.job_dir / "job.json").write_text("{}")

    def tearDown(self):
        tool.STATE_ROOT = self.saved_root

    def wait_with_game_using(self, used):
        run = {"pid": 1, "started": "now", "game_log": str(self.state / "game.log")}
        with mock.patch.object(self.instance, "load_run", return_value=run), \
                mock.patch.object(self.instance, "open_run", return_value=run), \
                mock.patch.object(self.instance, "stop_process") as stop, \
                mock.patch.object(tool, "memory_used", return_value=used), \
                mock.patch("builtins.print"):
            result = self.instance.wait_for_job("1", tool.LogTail(self.job_dir / "command.log"))

        return result, stop

    def test_a_game_past_the_memory_limit_is_closed(self):
        _, stop = self.wait_with_game_using(tool.MEMORY_LIMIT_BYTES + 1)
        stop.assert_called_once()

    def test_a_command_whose_game_passed_the_memory_limit_fails(self):
        result, _ = self.wait_with_game_using(tool.MEMORY_LIMIT_BYTES + 1)
        self.assertNotEqual(result["status"], 0)
        self.assertIn("memory", result["message"])

    def test_the_memory_of_a_running_process_is_read(self):
        self.assertGreater(tool.memory_used(os.getpid()), 0)

    def test_linux_memory_counts_resident_and_swapped_pages(self):
        status = "Name:\tlove\nVmRSS:\t   2048 kB\nVmSwap:\t    1024 kB\n"
        self.assertEqual(tool.linux_memory_from_status(status), 3072 * 1024)


class SavePathTests(unittest.TestCase):
    def test_macos_saves_under_application_support(self):
        roots = tool.save_roots("darwin", {}, Path("/Users/j"))
        self.assertEqual(roots, (Path("/Users/j/Library/Application Support/LOVE"),
                                 Path("/Users/j/Library/Application Support/Panel Attack")))

    def test_linux_saves_under_local_share(self):
        roots = tool.save_roots("linux", {}, Path("/home/j"))
        self.assertEqual(roots, (Path("/home/j/.local/share/love"), Path("/home/j/.local/share/Panel Attack")))

    def test_linux_saves_follow_xdg_data_home(self):
        roots = tool.save_roots("linux", {"XDG_DATA_HOME": "/data"}, Path("/home/j"))
        self.assertEqual(roots, (Path("/data/love"), Path("/data/Panel Attack")))


class StateRootTests(unittest.TestCase):
    # macOS deletes files under /tmp that go three days untouched, which lost the record of games still running
    def test_state_is_kept_out_of_the_temporary_folder(self):
        self.assertEqual(tool.choose_state_root({}, Path("/home/j")), Path("/home/j/.local/state/panelAttackControl"))

    def test_state_follows_xdg_state_home(self):
        self.assertEqual(tool.choose_state_root({"XDG_STATE_HOME": "/state"}, Path("/home/j")),
                         Path("/state/panelAttackControl"))


class OldStateTests(unittest.TestCase):
    def setUp(self):
        self.state = Path(tempfile.mkdtemp())
        patcher = mock.patch.object(tool, "STATE_ROOT", self.state)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.old = time.time() - (tool.KEEP_STATE_DAYS + 1) * 86400

    def write(self, path, text="{}", old=True):
        target = self.state / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)
        if old:
            for changed in [target] + [parent for parent in target.parents if self.state in parent.parents]:
                os.utime(changed, (self.old, self.old))

        return target

    def record_game(self, identity, run):
        """The record of a game opened long ago, running only when its start time is "now"."""
        directory = self.state / identity / "runs" / run
        return self.write(identity + "/current.json", json.dumps({"pid": 1, "started": "now", "dir": str(directory)}))

    def remove_old_state(self, started="now"):
        with mock.patch.object(tool, "started_at", return_value=started):
            tool.remove_old_state()

    def test_a_profile_untouched_for_days_is_removed(self):
        self.write("x/runs/1/game.log")
        self.remove_old_state()
        self.assertFalse((self.state / "x").exists())

    def test_the_record_of_a_game_that_still_runs_is_kept(self):
        record = self.record_game("x", "1")
        control = self.write("x/runs/1/control.json")
        self.remove_old_state()
        self.assertTrue(record.exists())
        self.assertTrue(control.exists())

    def test_the_record_of_a_game_that_is_gone_is_removed(self):
        self.record_game("x", "1")
        self.remove_old_state(started=None)
        self.assertFalse((self.state / "x").exists())

    def test_the_command_a_running_game_is_on_is_kept(self):
        self.record_game("x", "1")
        job = self.write("x/jobs/1/job.json")
        self.remove_old_state()
        self.assertTrue(job.exists())

    def test_old_finished_commands_of_a_running_game_are_removed(self):
        self.record_game("x", "2")
        self.write("x/runs/1/game.log")
        self.write("x/jobs/1/job.json")
        self.write("x/jobs/1/result.json")
        self.remove_old_state()
        self.assertFalse((self.state / "x" / "runs" / "1").exists())
        self.assertFalse((self.state / "x" / "jobs" / "1").exists())

    def test_a_profile_used_lately_keeps_its_recent_commands_alone(self):
        self.write("x/jobs/1/result.json")
        recent = self.write("x/jobs/2/result.json", old=False)
        self.remove_old_state()
        self.assertTrue(recent.exists())
        self.assertFalse((self.state / "x" / "jobs" / "1").exists())

    def test_a_folder_whose_log_is_still_written_is_kept(self):
        self.write("x/jobs/1/shots/a.png")
        log = self.write("x/jobs/1/command.log")
        os.utime(log)
        self.remove_old_state()
        self.assertTrue(log.exists())

    def test_it_looks_once_a_day(self):
        self.remove_old_state()
        self.write("x/runs/1/game.log")
        self.remove_old_state()
        self.assertTrue((self.state / "x").exists())


class GameEnvironmentTests(unittest.TestCase):
    def test_the_league_and_seed_log_default_to_beside_this_checkout(self):
        environment = tool.game_environment({}, Path("/run/control.json"), Path("/work/control"))
        self.assertEqual(environment["CPU_LEAGUE"], "/work/panel-attack-cpu-league")
        self.assertEqual(environment["HILLCLIMB_SEEDS"], "/work/hillclimb/seeds.tsv")

    def test_a_league_already_set_is_kept(self):
        environment = tool.game_environment({"CPU_LEAGUE": "/league"}, Path("/run/control.json"), Path("/work/control"))
        self.assertEqual(environment["CPU_LEAGUE"], "/league")


class SiblingTests(unittest.TestCase):
    def setUp(self):
        self.state = Path(tempfile.mkdtemp())
        self.saved_root = tool.STATE_ROOT
        tool.STATE_ROOT = self.state
        self.instance = tool.Instance("panel-attack-testing-x", None, None)

    def tearDown(self):
        tool.STATE_ROOT = self.saved_root

    def test_a_game_another_run_holds_is_skipped(self):
        held_dir = self.state / "panel-attack-testing-x-2"
        held_dir.mkdir()
        held = open(held_dir / "reserved.lock", "w")
        fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        sibling, lock = self.instance.reserve_sibling()
        self.assertEqual(sibling.identity, "panel-attack-testing-x-3")
        lock.close()
        held.close()

    def test_a_released_game_is_reused(self):
        first, lock = self.instance.reserve_sibling()
        lock.close()
        second, lock = self.instance.reserve_sibling()
        self.assertEqual(first.identity, second.identity)
        lock.close()

    # a run that was killed leaves its scripts behind, and nobody is waiting for them any more
    def test_scripts_left_by_a_killed_run_are_canceled(self):
        queue = self.state / "panel-attack-testing-x-2" / "queue"
        queue.mkdir(parents=True)
        (queue / "20260913-1.json").write_text(json.dumps({"script": "a.lua", "scriptArgs": {}}))
        sibling, lock = self.instance.reserve_sibling()
        self.assertEqual(sibling.identity, "panel-attack-testing-x-2")
        self.assertEqual(sibling.waiting_jobs(), [])
        lock.close()


class WindowReuseTests(unittest.TestCase):
    def setUp(self):
        self.saved = tool.STATE_ROOT, tool.LOVE_SAVE_ROOT
        tool.STATE_ROOT, tool.LOVE_SAVE_ROOT = Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp())
        self.checkout, self.other_checkout = make_checkout(), make_checkout()
        self.pids = itertools.count(1)
        self.alive = set()
        patches = [mock.patch.object(tool.subprocess, "Popen", side_effect=self.start_process),
                   mock.patch.object(tool, "started_at", side_effect=lambda pid: "now" if pid in self.alive else None),
                   mock.patch.object(tool.os, "kill", side_effect=lambda pid, _: self.alive.discard(pid)),
                   mock.patch.object(tool, "START_OVER_SECONDS", 0.2)]
        self.popen = patches[0].start()
        for patch in patches[1:]:
            patch.start()
        self.addCleanup(mock.patch.stopall)

    def tearDown(self):
        tool.STATE_ROOT, tool.LOVE_SAVE_ROOT = self.saved

    def start_process(self, *_, **__):
        pid = next(self.pids)
        self.alive.add(pid)

        return mock.Mock(pid=pid)

    def instance(self, window=None, **options):
        return tool.Instance("panel-attack-testing-x", window, None, self.checkout, **options)

    def run_command(self, instance, starts_over=True):
        """A command's game from start to end, starting over as the real one does. Returns its identity and run."""
        sibling, lock = instance.reserve_sibling()
        run, _ = sibling.open_game()
        if starts_over:
            (Path(run["dir"]) / "control.json.waiting").touch()
        sibling.end_run()
        lock.close()

        return sibling.identity, run

    def test_the_next_command_runs_in_the_same_process(self):
        _, first = self.run_command(self.instance())
        _, second = self.run_command(self.instance())
        self.assertEqual(first["pid"], second["pid"])

    def test_a_reused_game_gets_the_commands_own_options(self):
        self.run_command(self.instance())
        sibling, lock = self.instance(window="640x360", release=True).reserve_sibling()
        sibling.game_log = tool.STATE_ROOT / "second.log"
        run, _ = sibling.open_game()
        lock.close()
        control = json.loads(Path(run["dir"], "control.json").read_text())
        self.assertEqual((control["window"], control["debug"], control["log"]),
                         ("640x360", False, str(tool.STATE_ROOT / "second.log")))
        self.assertFalse(sibling.is_waiting(run))

    def test_a_game_that_does_not_start_over_is_closed(self):
        self.run_command(self.instance(), starts_over=False)
        self.assertEqual(self.alive, set())

    def test_a_game_stopped_in_the_middle_of_a_command_is_closed(self):
        sibling, lock = self.instance().reserve_sibling()
        sibling.open_game()
        (sibling.jobs_dir / "1").mkdir()
        (sibling.jobs_dir / "1" / "job.json").write_text("{}")
        sibling.end_run()
        lock.close()
        self.assertEqual(self.alive, set())

    def test_a_windowless_command_leaves_the_waiting_window_to_the_next_one(self):
        windowed, first = self.run_command(self.instance())
        windowless, _ = self.run_command(self.instance(window="none"))
        self.assertNotEqual(windowed, windowless)
        self.assertEqual(self.alive, {first["pid"]})

    def test_a_game_in_front_is_closed_after_its_command(self):
        self.run_command(self.instance(front=True))
        self.assertEqual(self.alive, set())

    # what a process reads from its environment as it starts cannot be changed from outside
    def test_a_game_started_with_another_environment_is_replaced(self):
        _, first = self.run_command(self.instance())
        with mock.patch.dict(tool.os.environ, {"CLAIMS_TRACE": "1"}):
            _, second = self.run_command(self.instance())
        self.assertNotEqual(first["pid"], second["pid"])
        self.assertEqual(self.alive, {second["pid"]})

    def test_a_game_of_another_checkout_is_replaced(self):
        _, first = self.run_command(self.instance())
        self.checkout = self.other_checkout
        _, second = self.run_command(self.instance())
        self.assertNotEqual(first["pid"], second["pid"])


if __name__ == "__main__":
    unittest.main()
