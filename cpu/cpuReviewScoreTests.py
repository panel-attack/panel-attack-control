import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import cpuReviewScore as score


class LineKindsTests(unittest.TestCase):
    def test_counts_code_comment_and_blank_lines(self):
        text = "-- header\nlocal a = 1\n\nlocal b = 2 -- trailing\n"
        self.assertEqual(score.count_line_kinds(text), {"code": 2, "comment": 1, "blank": 1, "total": 4})

    def test_counts_every_line_of_a_long_comment_as_comment(self):
        text = "--[[ one\ntwo\nthree ]]\nlocal a = 1\n"
        self.assertEqual(score.count_line_kinds(text)["comment"], 3)

    def test_counts_every_line_of_a_long_string_as_code(self):
        text = "local s = [==[\n-- not a comment\n]==]\n"
        self.assertEqual(score.count_line_kinds(text), {"code": 3, "comment": 0, "blank": 0, "total": 3})


class FunctionTests(unittest.TestCase):
    def test_names_module_method_and_local_functions(self):
        text = "function M.a()\nend\nfunction M:b()\nend\nlocal function c()\nend\nM.d = function()\nend\n"
        names = [f["name"] for f in score.find_functions(text)]
        self.assertEqual(names, ["M.a", "M:b", "c", "M.d"])

    def test_measures_a_function_from_its_keyword_to_its_end(self):
        text = "local function f()\n  if x then\n    return 1\n  end\nend\n"
        self.assertEqual(score.find_functions(text)[0]["lines"], 5)

    def test_does_not_close_a_function_on_an_end_inside_a_string_or_comment(self):
        text = "local function f()\n  local s = \"end\" -- end\nend\n"
        self.assertEqual(score.find_functions(text)[0]["end"], 3)

    def test_counts_a_for_loop_and_its_do_as_one_block(self):
        text = "local function f()\n  for i = 1, 2 do\n    while x do\n      if y then\n      end\n    end\n  end\nend\n"
        self.assertEqual(score.find_functions(text)[0]["depth"], 3)

    def test_charges_nesting_to_the_innermost_function(self):
        text = "local function outer()\n  local inner = function()\n    if a then\n      if b then\n      end\n    end\n  end\nend\n"
        depths = {f["name"]: f["depth"] for f in score.find_functions(text)}
        self.assertEqual(depths, {"outer": 1, "inner": 2})


class RequireTests(unittest.TestCase):
    def test_reads_a_require_appended_to_the_folder_variable(self):
        entry = score.find_requires('local Board = require(here .. ".Board")\n')[0]
        self.assertEqual((entry["prefix"], entry["path"]), ("here", ".Board"))
        self.assertEqual(score.get_required_module(entry, {"Board"}), "Board")

    def test_reads_a_full_package_path(self):
        entry = score.find_requires('local Fall = require("common.engine.computerPlayers.StateBasedCPU.Fall")\n')[0]
        self.assertEqual(score.get_required_module(entry, {"Fall"}), "Fall")

    def test_ignores_a_require_outside_the_cpu(self):
        entry = score.find_requires('local consts = require("common.engine.consts")\n')[0]
        self.assertIsNone(score.get_required_module(entry, {"Board"}))

    def test_marks_a_require_inside_a_function_as_not_at_the_top(self):
        text = 'local A = require("a")\nlocal function f()\n  return require("b")\nend\n'
        self.assertEqual([r["atTop"] for r in score.find_requires(text)], [True, False])

    def test_ignores_a_require_in_a_comment(self):
        self.assertEqual(score.find_requires('-- require("a")\n'), [])


class GraphTests(unittest.TestCase):
    def test_finds_a_cycle(self):
        self.assertEqual(score.find_cycles({"A": {"B"}, "B": {"A"}, "C": {"A"}}), [["A", "B"]])

    def test_finds_no_cycle_in_a_chain(self):
        self.assertEqual(score.find_cycles({"A": {"B"}, "B": {"C"}, "C": set()}), [])

    def test_counts_ranking_requiring_search_as_a_back_edge(self):
        report = score.build_require_report({"Priority": {"Coming", "Board"}, "Coming": {"Board"}, "Board": set()})
        self.assertEqual(report["backEdges"], ["Priority->Coming"])


class KnobTests(unittest.TestCase):
    def test_counts_caps_constants_assigned_numbers(self):
        code = score.get_lines_without_comments("Board.FLASH_FRAMES = 28\nlocal LIMIT = -3\nlocal NAME = \"x\"\nlocal lower = 4\n")
        self.assertEqual(score.find_numeric_knobs(code), {"FLASH_FRAMES", "LIMIT"})

    def test_ignores_a_comparison(self):
        self.assertEqual(score.find_numeric_knobs(["if LIMIT == 3 then"]), set())

    def test_ignores_a_constant_in_a_comment(self):
        self.assertEqual(score.find_numeric_knobs(score.get_lines_without_comments("-- LIMIT = 3\n")), set())


class InstrumentationTests(unittest.TestCase):
    def test_matches_tracing_auditing_and_found_counters(self):
        for line in ["self.tracing = true", "ClaimAudit.count(x)", "self.found.reach = 1", "if self.verifying then",
                     "x = os.getenv(\"A\")", "logger.trace(s)"]:
            self.assertRegex(line, score.INSTRUMENTATION)

    def test_does_not_match_retrace_or_a_claimed_cell(self):
        for line in ["self.retrace = Retrace.after(m)", "local arrived = colors[claimed + 1]", "local found = {}"]:
            self.assertNotRegex(line, score.INSTRUMENTATION)

    def test_counts_a_function_named_for_instrumentation_whole(self):
        defined = [{"name": "M:auditPlan", "start": 2, "end": 4}, {"name": "M:play", "start": 5, "end": 6}]
        self.assertEqual(score.find_instrumentation_lines("M", 6, defined, {6}), {2, 3, 4, 6})


class ModeCheckTests(unittest.TestCase):
    def test_matches_a_stack_count_compared_to_one(self):
        self.assertRegex("return ok and #self.match.stacks == 1", score.MODE_CHECK)

    def test_does_not_match_an_empty_match_check(self):
        self.assertNotRegex("if #match.stacks == 0 then", score.MODE_CHECK)


class NoCpuTests(unittest.TestCase):
    def test_a_checkout_without_the_cpu_is_refused_by_name(self):
        with tempfile.TemporaryDirectory() as root:
            with self.assertRaises(SystemExit) as raised:
                score.score(score.WorkingTree(root))
        self.assertIn(score.CPU_DIR, str(raised.exception))


class ProductionTests(unittest.TestCase):
    def test_excludes_docs_and_verification(self):
        kept = [p for p in ["Board.lua", "docs/Notes.lua", "verification/Boards.lua", "verification.lua", "docs/ReviewPlan.md"]
                if score.is_production(p)]
        self.assertEqual(kept, ["Board.lua"])


class InternalReachTests(unittest.TestCase):
    def test_requiring_a_module_and_calling_its_functions_is_fine(self):
        text = ('local Board = require(CPU_MODULES .. "Board")\nlocal CPU = require(CPU_MODULES .. "StateBasedCPU")\n'
                'local b = Board.new()\nBoard.trimmedRows(b)\nlocal c = CPU()\n')
        self.assertEqual(score.find_internal_lines(text, {"Board", "StateBasedCPU"}), set())

    def test_counts_replacing_a_module_function(self):
        text = 'local Board = require(CPU_MODULES .. "Board")\nBoard.new = function() end\n'
        self.assertEqual(score.find_internal_lines(text, {"Board", "StateBasedCPU"}), {2})

    def test_counts_a_private_field_of_the_player(self):
        self.assertEqual(score.find_internal_lines("x = player.implementation.allowance\n", {"StateBasedCPU"}), {1})

    def test_wrapping_the_input_the_arena_asks_for_is_fine(self):
        text = "local getInput = player.implementation.getInput\nplayer.implementation.getInput = function(self) end\n"
        self.assertEqual(score.find_internal_lines(text, {"StateBasedCPU"}), set())

    def test_counts_replacing_a_function_of_a_module_from_a_support_table(self):
        text = "local Fall = Support.Fall\nFall.project = nil\nFall.project(b)\n"
        self.assertEqual(score.find_internal_lines(text, {"Fall", "StateBasedCPU"}), {2})


class TestOnlyMembersTests(unittest.TestCase):
    def test_a_member_only_tests_name_is_listed(self):
        tests = ['local Board = require(CPU_MODULES .. "Board")\nBoard.new()\nBoard.trimmedRows(b)\n']
        self.assertEqual(score.find_test_only_members(tests, {"Board", "StateBasedCPU"}, {"Board": {"new"}}), {"Board.trimmedRows"})


class PublicMembersTests(unittest.TestCase):
    def test_a_member_is_public_when_another_module_uses_it(self):
        sources = {
          "Board": "local Board = {}\nfunction Board.new() end\nfunction Board.helper() end\nBoard.helper()\nreturn Board\n",
          "Fall": 'local here = ...\nlocal Board = require(here .. ".Board")\nlocal b = Board.new()\n',
        }
        self.assertEqual(score.find_public_members(sources, {"Board", "Fall"}), {"Board": {"new"}})

    def test_an_aliased_require_still_names_the_module(self):
        sources = {"Board": "return {}\n", "Fall": 'local B = require(here .. ".Board")\nB.lowest(x)\n'}
        self.assertEqual(score.find_public_members(sources, {"Board", "Fall"}), {"Board": {"lowest"}})


if __name__ == "__main__":
    unittest.main()
