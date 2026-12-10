#!/usr/bin/env python3
"""Tests for encode.py. Run with: python3 guides/glossaryClips/encodeTests.py"""

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import encode

GEOMETRY = {"scale": 3, "panelX": 4, "panelY": 4, "displacement": 16}
FRAME_SIZE = (312, 612)


class SaveFolderTests(unittest.TestCase):
    def test_macos_frames_are_under_application_support(self):
        self.assertEqual(encode.love_saves("darwin", {}, Path("/Users/j")),
                         Path("/Users/j/Library/Application Support/LOVE"))

    def test_linux_frames_are_under_local_share(self):
        self.assertEqual(encode.love_saves("linux", {}, Path("/home/j")), Path("/home/j/.local/share/love"))


class CropTests(unittest.TestCase):
    # the frame's bottom edge is right under the bottom row, and a white line under a clip reads as
    # part of the board, so the margin is only above
    def test_one_row_is_cut_to_the_bottom_row_with_a_margin_above_it(self):
        left, top, right, bottom = encode.crop_box(GEOMETRY, FRAME_SIZE, rows=1)
        # the bottom row's top edge is 4 + 11 * 16 + 16 = 180 in the game's pixels
        self.assertEqual(top, (180 - encode.MARGIN) * 3)
        self.assertEqual(bottom, 196 * 3)

    def test_more_rows_reach_higher_up_the_board(self):
        _, one, _, _ = encode.crop_box(GEOMETRY, FRAME_SIZE, rows=1)
        _, five, _, _ = encode.crop_box(GEOMETRY, FRAME_SIZE, rows=5)
        self.assertEqual(one - five, 4 * 16 * 3)

    # the frame's right edge is cut away at the board's last column
    def test_the_crop_ends_at_the_right_edge_of_the_board(self):
        _, _, right, _ = encode.crop_box(GEOMETRY, FRAME_SIZE, rows=3)
        self.assertEqual(right, (4 + 6 * 16) * 3)

    def test_the_crop_is_moved_right_by_the_room_left_of_the_board(self):
        _, _, right, _ = encode.crop_box(dict(GEOMETRY, left=39), (351, 612), rows=3)
        self.assertEqual(right, 39 + (4 + 6 * 16) * 3)

    # a clip filmed without the frame starts at the board's first column, and one with the frame
    # keeps its left side and whatever is beside it
    def test_a_clip_without_the_frame_starts_at_the_left_edge_of_the_board(self):
        left, _, _, _ = encode.crop_box(dict(GEOMETRY, left=39), (351, 612), rows=3)
        self.assertEqual(left, 39 + 4 * 3)

    def test_a_clip_with_the_frame_keeps_everything_left_of_the_board(self):
        left, _, _, _ = encode.crop_box(dict(GEOMETRY, left=39), (351, 612), rows=3, framed=True)
        self.assertEqual(left, 0)

    def test_a_clip_with_the_frame_keeps_its_right_side_as_wide_as_its_left(self):
        _, _, right, _ = encode.crop_box(dict(GEOMETRY, left=39), (351, 612), rows=3, framed=True)
        self.assertEqual(right, 39 + (4 + 6 * 16 + 4) * 3)

    # garbage sent to the board shows in the telegraph above it and falls in through its top
    def test_a_crop_of_the_whole_board_keeps_the_telegraph_above_it(self):
        geometry = dict(GEOMETRY, above=20)
        _, top, _, bottom = encode.crop_box(geometry, (312, 612 + 60), rows=12)
        self.assertEqual(top, 0)
        self.assertEqual(bottom, (20 + 196) * 3)

    def test_a_crop_of_the_bottom_rows_is_moved_down_by_the_room_above_the_board(self):
        _, top, _, _ = encode.crop_box(dict(GEOMETRY, above=20), (312, 612 + 60), rows=1)
        self.assertEqual(top, (20 + 180 - encode.MARGIN) * 3)

    # a term about what comes in over the top keeps the top of the board and leaves the rest
    def test_a_crop_can_stop_above_the_bottom_of_the_board(self):
        _, top, _, bottom = encode.crop_box(dict(GEOMETRY, above=20), (312, 612 + 60), rows=12, lowest=7)
        self.assertEqual(top, 0)
        # row 7's bottom edge is 20 + 4 + 4 * 16 + 16 + 16 = 120 in the game's pixels
        self.assertEqual(bottom, 120 * 3)

    def test_a_crop_taller_than_the_frame_stops_at_its_top(self):
        _, top, _, _ = encode.crop_box(GEOMETRY, FRAME_SIZE, rows=14)
        self.assertEqual(top, 0)


class TrimTests(unittest.TestCase):
    def test_a_clip_with_a_chain_ends_a_while_after_its_last_card_appears(self):
        events = [{"event": "swap", "frame": 31}, {"event": "x2", "frame": 102}, {"event": "x3", "frame": 160}]
        self.assertEqual(encode.last_frame({}, {"events": events}, 400), 160 + encode.CARD_SHOWN)

    def test_a_combo_card_ends_a_clip_as_a_chain_card_does(self):
        events = [{"event": "match", "frame": 35}, {"event": "+4", "frame": 35}]
        self.assertEqual(encode.last_frame({}, {"events": events}, 400), 35 + encode.CARD_SHOWN)

    def test_a_clip_without_a_card_runs_to_the_end_of_its_film(self):
        self.assertEqual(encode.last_frame({}, {"events": [{"event": "swap", "frame": 31}]}, 400), 400)

    def test_a_clip_that_names_its_end_ends_there(self):
        events = [{"event": "x2", "frame": 102}]
        self.assertEqual(encode.last_frame({"to": 300}, {"events": events}, 400), 300)

    def test_a_clip_that_ends_on_the_rise_but_never_rose_plays_to_its_last_frame(self):
        events = [{"event": "+4", "frame": 40}]
        self.assertEqual(encode.last_frame({"to": "rise"}, {"events": events}, 600), 600)

    def test_a_clip_that_ends_on_the_rise_ends_a_while_after_the_stack_last_starts_rising(self):
        events = [{"event": "+4", "frame": 40}, {"event": "rise", "frame": 120}, {"event": "rise", "frame": 300}]
        self.assertEqual(encode.last_frame({"to": "rise"}, {"events": events}, 600), 300 + encode.RISE_SHOWN)

    def test_a_card_near_the_end_of_the_film_does_not_reach_past_it(self):
        self.assertEqual(encode.last_frame({}, {"events": [{"event": "x2", "frame": 390}]}, 400), 400)

    # a video has one frame rate, so the last frame is held by showing it again for two seconds
    def test_the_last_frame_is_held_for_two_seconds(self):
        self.assertEqual(encode.frame_order(3), [0, 1] + [2] * (1 + 2 * encode.FPS))

    # a clip of something that loops on its own - a cursor running, a board rising - plays straight
    # back into its start
    def test_a_clip_can_loop_without_holding_its_last_frame(self):
        self.assertEqual(encode.frame_order(3, hold=False), [0, 1, 2])


class UpscaleTests(unittest.TestCase):
    # browsers smooth a video they scale up for a high density screen, whatever the page asks, so
    # the clip carries twice the pixels and is shown at half its size
    def test_a_frame_is_enlarged_by_the_upscale_factor(self):
        from PIL import Image
        self.assertEqual(encode.upscale(Image.new("RGB", (3, 5))).size, (3 * encode.UPSCALE, 5 * encode.UPSCALE))

    def test_every_pixel_becomes_a_solid_block(self):
        from PIL import Image
        image = Image.new("RGB", (2, 1), (0, 0, 0))
        image.putpixel((1, 0), (255, 0, 0))
        big = encode.upscale(image)
        self.assertEqual(big.getpixel((encode.UPSCALE - 1, 0)), (0, 0, 0))
        self.assertEqual(big.getpixel((encode.UPSCALE, 0)), (255, 0, 0))

    def test_the_page_size_undoes_the_upscale(self):
        self.assertEqual(encode.page_size((576, 396)), [288, 198])


class TitleTests(unittest.TestCase):
    def test_the_title_goes_in_a_strip_above_the_board_rather_than_over_it(self):
        from PIL import Image
        board = Image.new("RGB", (312, 264), (255, 0, 0))
        titled = encode.with_title(board, "Chain", 3)
        self.assertEqual(titled.size, (312, 264 + encode.TITLE_HEIGHT * 3))
        self.assertEqual(titled.getpixel((5, encode.TITLE_HEIGHT * 3)), (255, 0, 0))

    def test_the_title_is_written_in_capitals(self):
        self.assertEqual(encode.title_text({"title": "Chain Extension"}), "CHAIN EXTENSION")

    # "Pedestal (Support)" names the term twice for the reader of the page; the clip needs one name
    def test_a_title_with_another_name_in_brackets_keeps_only_the_first(self):
        self.assertEqual(encode.title_text({"title": "Pedestal (Support)"}), "PEDESTAL")


class GlossaryFileTests(unittest.TestCase):
    def setUp(self):
        self.site = Path(tempfile.mkdtemp())
        (self.site / "guide").mkdir()
        self.glossary = {"categories": [{"name": "Mechanics", "terms": [
            {"id": "chain", "title": "Chain", "image": "images/glossary/chain_diagram.png", "clip": {"rows": 4}},
            {"id": "das", "title": "DAS", "image": "images/glossary/das_diagram.png"}]}]}
        (self.site / "guide" / "glossary.js").write_text(
            "// a comment with = in it\nwindow.GLOSSARY = " + json.dumps(self.glossary, indent=2) + ";\n")

    def test_the_terms_are_read_from_after_the_assignment(self):
        terms = encode.terms(encode.read_glossary(self.site))
        self.assertEqual([t["id"] for t in terms], ["chain", "das"])

    def test_a_filmed_term_is_pointed_at_its_clip_and_the_rest_left_alone(self):
        encode.point_at_clips(self.site, {"chain": [288, 198]})
        terms = encode.terms(encode.read_glossary(self.site))
        self.assertEqual(terms[0]["image"], "images/glossary/chain.mp4")
        self.assertEqual(terms[1]["image"], "images/glossary/das_diagram.png")

    # the page reserves the clip's room before the video loads, and shows it at this size
    def test_a_filmed_term_keeps_the_size_the_page_shows_its_clip_at(self):
        encode.point_at_clips(self.site, {"chain": [288, 198]})
        terms = encode.terms(encode.read_glossary(self.site))
        self.assertEqual(terms[0]["size"], [288, 198])
        self.assertNotIn("size", terms[1])

    def test_the_comment_above_the_assignment_survives_a_rewrite(self):
        encode.point_at_clips(self.site, {"chain": [288, 198]})
        text = (self.site / "guide" / "glossary.js").read_text()
        self.assertTrue(text.startswith("// a comment with = in it\nwindow.GLOSSARY = "))


class HowToPlayFileTests(unittest.TestCase):
    def setUp(self):
        self.site = Path(tempfile.mkdtemp())
        (self.site / "guide").mkdir()
        self.how_to_play = {"title": "How to Play", "lessons": [
            {"name": "The Basics", "steps": [{"id": "moving", "title": "Moving", "clip": {"rows": 4}}]},
            {"name": "VS Mode", "steps": [{"id": "vs", "title": "Sending Garbage", "glossary": "incoming-garbage"}]}]}
        (self.site / "guide" / "howToPlay.js").write_text(
            "// Everything after the = is plain JSON\nwindow.HOW_TO_PLAY = " + json.dumps(self.how_to_play, indent=2) + ";\n")

    def test_the_steps_of_every_lesson_are_read(self):
        steps = encode.terms(encode.read_glossary(self.site, "howToPlay"))
        self.assertEqual([s["id"] for s in steps], ["moving", "vs"])

    # a step's id can be a glossary term's too, so the clips go in a folder of their own
    def test_a_filmed_step_is_pointed_at_its_clip_in_the_pages_own_folder(self):
        encode.point_at_clips(self.site, {"moving": [288, 198]}, "howToPlay")
        steps = encode.terms(encode.read_glossary(self.site, "howToPlay"))
        self.assertEqual(steps[0]["image"], "images/howToPlay/moving.mp4")
        self.assertEqual(steps[0]["size"], [288, 198])
        self.assertNotIn("image", steps[1])

    def test_the_assignment_survives_a_rewrite(self):
        encode.point_at_clips(self.site, {"moving": [288, 198]}, "howToPlay")
        text = (self.site / "guide" / "howToPlay.js").read_text()
        self.assertTrue(text.startswith("// Everything after the = is plain JSON\nwindow.HOW_TO_PLAY = {"))

    def test_a_steps_film_is_looked_for_under_its_pages_capture_folder(self):
        root = Path(tempfile.mkdtemp())
        (root / "profile" / "capture" / "howToPlay" / "moving").mkdir(parents=True)
        (root / "profile" / "capture" / "howToPlay" / "moving" / "frame.json").write_text("{}")
        self.assertEqual(encode.newest_film("moving", page="howToPlay", saves=root),
                         root / "profile" / "capture" / "howToPlay" / "moving")
        self.assertIsNone(encode.newest_film("moving", saves=root))


class LessonsFileTests(unittest.TestCase):
    def test_a_lessons_example_is_pointed_at_its_clip_in_the_lessons_folder(self):
        site = Path(tempfile.mkdtemp())
        (site / "guide").mkdir()
        lessons = {"lessons": [{"name": "Your First Combos", "steps": [{"id": "vertical-4", "title": "Vertical +4", "clip": {}}]}]}
        (site / "guide" / "lessons.js").write_text("window.GUIDE_LESSONS = " + json.dumps(lessons) + ";\n")
        encode.point_at_clips(site, {"vertical-4": [96, 120]}, "lessons")
        examples = encode.terms(encode.read_glossary(site, "lessons"))
        self.assertEqual(examples[0]["image"], "images/lessons/vertical-4.mp4")


if __name__ == "__main__":
    unittest.main()
