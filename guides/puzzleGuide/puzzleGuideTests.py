#!/usr/bin/env python3
"""Tests for animate.py and buildGuide.py. Run with: python3 puzzleGuideTests.py"""

import os
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
os.environ["PUZZLE_ANIM"] = tempfile.mkdtemp()
os.environ.pop("PUZZLE_STUDY", None)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import animate
import buildGuide

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
TEMPLATE = open(os.path.join(HERE, "template.html")).read()

# a board at rest is displaced by a whole row, and rises by counting it down
GEOMETRY = {"scale": 3, "panelX": 4, "panelY": 4, "displacement": 16}


class FramesFolderTests(unittest.TestCase):
    def test_macos_frames_are_under_application_support(self):
        self.assertEqual(animate.get_frames_folder("darwin", {}, "/Users/j"),
                         "/Users/j/Library/Application Support/LOVE/Panel Attack/capture")

    def test_linux_frames_are_under_local_share(self):
        self.assertEqual(animate.get_frames_folder("linux", {}, "/home/j"), "/home/j/.local/share/love/Panel Attack/capture")


class CropTests(unittest.TestCase):
    # the frame is not filmed, and a sliver of where it would be reads as part of the board
    def test_the_crop_is_the_board_columns_exactly(self):
        left, _, right, _ = animate.get_crop_box(GEOMETRY, (312, 612), top=0)
        self.assertEqual(left, 4 * 3)
        self.assertEqual(right, (4 + 6 * 16) * 3)

    # under the bottom row is the row the board will rise into, which the wall covers in the game
    # and nothing covers here
    def test_the_crop_ends_under_the_bottom_row(self):
        _, _, _, bottom = animate.get_crop_box(GEOMETRY, (312, 612), top=0)
        self.assertEqual(bottom, (4 + 12 * 16) * 3)

    def test_a_risen_board_is_cut_where_its_bottom_row_is(self):
        _, _, _, bottom = animate.get_crop_box(dict(GEOMETRY, displacement=11), (312, 612), top=0)
        self.assertEqual(bottom, (4 + 11 * 16 + 11) * 3)

    def test_the_top_is_where_the_clip_starts_to_matter(self):
        _, top, _, _ = animate.get_crop_box(GEOMETRY, (312, 612), top=90)
        self.assertEqual(top, 90)


class VideoTests(unittest.TestCase):
    def test_a_frame_is_enlarged_with_hard_pixel_edges(self):
        image = Image.new("RGB", (2, 1), (0, 0, 0))
        image.putpixel((1, 0), (255, 0, 0))
        big = animate.upscale(image)
        self.assertEqual(big.size, (2 * animate.UPSCALE, animate.UPSCALE))
        self.assertEqual(big.getpixel((animate.UPSCALE - 1, 0)), (0, 0, 0))
        self.assertEqual(big.getpixel((animate.UPSCALE, 0)), (255, 0, 0))

    # the solution loops, and a board that restarts the moment it is solved never shows it solved
    def test_the_solved_board_is_held_before_the_clip_starts_again(self):
        self.assertEqual(animate.get_frame_order(3), [0, 1] + [2] * (1 + animate.HOLD_SECONDS * animate.FPS))

    def test_a_puzzle_is_written_as_a_video_beside_its_still(self):
        self.assertEqual(animate.get_clip_path("classic/set-1/01"), os.path.join(animate.OUT, "classic/set-1/01.mp4"))


class GameTextTests(unittest.TestCase):
    ENGLISH = {"name_mission": "Missions", "name_novice": "Novice", "name_quake": "Earthquake Chains",
               "name_deeper": "Earthquake Chains", "about_quake": "Learn earthquakes", "about_deeper": "Go deeper"}

    def puzzles(self):
        quake = {"Set Name": "name_quake", "Description": "about_quake",
                 "Puzzles": [{"Help Description": "First"}, {}]}
        deeper = {"Set Name": "name_deeper", "Description": "about_deeper",
                  "Puzzles": [{}, {"Help Description": "Fourth"}]}
        novice = {"Set Name": "name_novice", "Puzzle Sets": [quake, deeper]}
        return {"Puzzle Sets": [{"Set Name": "name_mission", "Puzzle Sets": [novice]}]}

    def test_a_set_path_drops_its_parents_name_off_its_own(self):
        self.assertEqual(buildGuide.get_set_path(["Classic", "Classic Set 1"]), "classic/set-1")
        self.assertEqual(buildGuide.get_set_path(["Missions", "Intermediate", "Intermediate Inserts"]),
                         "missions/intermediate/inserts")

    def test_a_set_is_described_in_the_games_english(self):
        text = buildGuide.get_game_text(self.puzzles(), self.ENGLISH)
        self.assertEqual(text["missions/novice/earthquake-chains"]["descriptions"][0], "Learn earthquakes")

    # the study numbers puzzles through every set that lands on the same path, and so does this
    def test_sets_sharing_a_path_are_numbered_through(self):
        text = buildGuide.get_game_text(self.puzzles(), self.ENGLISH)["missions/novice/earthquake-chains"]
        self.assertEqual(text["help"], {1: "First", 4: "Fourth"})
        self.assertEqual(text["descriptions"], ["Learn earthquakes", "Go deeper"])


class PageTests(unittest.TestCase):
    def card(self, help_text=None):
        report = {"type": "chain", "events": [{"kind": "swap"}], "matches": []}
        return buildGuide.render_puzzle_card(report, help_text, True, 288, 150, "classic/set-1", 1, "../")

    def test_a_card_shows_the_games_help_text_as_written(self):
        self.assertIn('<p class="note">Match 4 &amp; more<br>It gives stop time</p>',
                      self.card("Match 4 & more\nIt gives stop time"))

    def test_a_card_without_help_text_has_no_note(self):
        self.assertNotIn('class="note"', self.card())

    def test_a_card_plays_the_video(self):
        self.assertIn('data-anim="../anim/classic/set-1/01.mp4"', self.card())

    def test_a_card_starts_on_the_still(self):
        self.assertIn('<img src="../anim/classic/set-1/01.png" width="288" height="150"', self.card())

    # the video carries twice the still's pixels and is shown at the still's size
    def test_the_page_plays_the_video_at_the_still_size(self):
        script = open(os.path.join(HERE, "puzzles.js")).read()
        self.assertIn("document.createElement(\"video\")", script)
        self.assertIn("video.width = image.width", script)

    # until it plays, and wherever autoplay is refused, the video shows the board it starts from
    def test_the_video_shows_the_still_until_it_plays(self):
        self.assertIn("video.poster = figure.dataset.still", open(os.path.join(HERE, "puzzles.js")).read())

    def test_a_set_page_loads_the_scripts_that_play_its_solutions(self):
        page = buildGuide.render(TEMPLATE, "t", "", "", "../", buildGuide.SET_SCRIPTS)
        self.assertIn('<script src="../../clips.js"></script>', page)
        self.assertIn('<script src="../puzzles.js"></script>', page)

    # the server sends Cache-Control: no-cache for stylesheets and scripts, so a browser checks for a
    # new copy on every load and a page has no version number to keep in step
    def test_a_page_asks_for_its_stylesheets_and_scripts_by_name_alone(self):
        page = buildGuide.render(TEMPLATE, "t", "", "", "../", buildGuide.SET_SCRIPTS)
        for name in ("style.css", "guide.css", "header.js", "clips.js", "puzzles.js"):
            self.assertIn('%s"' % name, page)
        self.assertNotIn("?v=", page)

    def test_the_overview_has_no_solutions_and_loads_no_scripts_for_them(self):
        page = buildGuide.render(TEMPLATE, "t", "", "", "")
        self.assertNotIn("clips.js", page)
        self.assertNotIn("puzzles.js", page)


class SetPageTests(unittest.TestCase):
    def setUp(self):
        category = {"name": "Missions"}
        self.pages = [(f"missions/intermediate/{path}", category,
                       {"name": name, "path": f"missions/intermediate/{path}", "count": 0})
                      for path, name in (("removes", "Intermediate · Removes"),
                                         ("inserts", "Intermediate · Intermediate Inserts"))]
        self.game_sets = {"missions/intermediate/removes": {"descriptions": ["Take out the panel"], "help": {}},
                         "missions/intermediate/inserts": {"descriptions": [], "help": {}}}

    def page(self, position):
        return buildGuide.render_set_page(self.pages, position, [], tempfile.mkdtemp(), self.game_sets)

    def test_a_set_page_shows_the_games_description_of_the_set(self):
        self.assertIn('<div class="set-description"><p>Take out the panel</p></div>', self.page(0)[2])

    def test_a_set_the_game_does_not_describe_has_no_description(self):
        self.assertNotIn("set-description", self.page(1)[2])

    def test_the_back_link_has_an_arrow_like_the_next_link(self):
        self.assertIn(">&larr; Back to Removes</a>", self.page(1)[2])

    def test_the_first_page_points_back_to_the_start_with_an_arrow(self):
        self.assertIn(">&larr; Back to the start</a>", self.page(0)[2])

    def test_a_set_whose_name_starts_with_its_tier_is_headed_by_its_name_alone(self):
        self.assertEqual(self.page(1)[1], "Intermediate Inserts")

    def test_a_set_is_headed_by_its_tier_and_name(self):
        self.assertEqual(self.page(0)[1], "Intermediate - Removes")


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.anim = tempfile.mkdtemp()
        self.out = tempfile.mkdtemp()
        self.pages = [("classic/set-1", {"name": "Classic"}, {"path": "classic/set-1", "count": 2})]

    def put(self, root, *names):
        for name in names:
            path = os.path.join(root, name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, "w").close()

    # a card with a still and no solution would offer a button that plays nothing
    def test_a_puzzle_needs_its_still_and_its_video_to_be_shown(self):
        self.put(self.anim, "classic/set-1/01.mp4", "classic/set-1/02.mp4", "classic/set-1/02.png")
        self.assertEqual(buildGuide.is_animated(self.anim, "classic/set-1", 1), False)
        self.assertEqual(buildGuide.is_animated(self.anim, "classic/set-1", 2), True)

    def test_only_the_puzzles_the_pages_show_are_copied(self):
        self.put(self.anim, "classic/set-1/01.mp4", "classic/set-1/01.png", "missions/old/01.mp4", "glossary/chain/0001.png")
        buildGuide.copy_animations(self.anim, self.out, self.pages)
        copied = sorted(os.path.relpath(os.path.join(here, n), self.out) for here, _, files in os.walk(self.out) for n in files)
        self.assertEqual(copied, ["anim/classic/set-1/01.mp4", "anim/classic/set-1/01.png"])

    # a clip left from a set that was since renamed or removed is never linked, and is only weight
    def test_a_rebuild_clears_what_the_last_build_copied(self):
        self.put(self.out, "anim/missions/old/01.mp4")
        buildGuide.copy_animations(self.anim, self.out, self.pages)
        self.assertFalse(os.path.exists(os.path.join(self.out, "anim/missions")))


if __name__ == "__main__":
    unittest.main()
