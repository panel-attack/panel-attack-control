#!/usr/bin/env python3
"""Tests for buildAchievements.py. Run with: python3 guides/achievements/buildAchievementsTests.py"""

import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import buildAchievements

CATALOG = {
    "version": 1,
    "levelEvery": 10,
    "difficulties": ["Beginner", "Novice"],
    "achievements": [
        {"id": "x3-chain", "name": None, "text": "x3 chain", "category": "Chains",
         "difficulty": "Beginner", "playersDone": 12, "detection": "match", "online": False,
         "source": "spreadsheet row 2", "order": 2},
        {"id": "x2-chain", "name": None, "text": "x2 chain", "category": "Chains",
         "difficulty": "Beginner", "playersDone": 12, "detection": "match", "online": False,
         "source": "spreadsheet row 1", "order": 1},
        {"id": "win-online", "name": "Online!", "text": "Win a ranked match", "category": "Online",
         "difficulty": "Novice", "playersDone": 3, "detection": "online", "online": True,
         "source": "a maintainer", "order": 3},
    ],
}


def assigned(text):
    return json.loads(text[text.index("{"):text.rindex("}") + 1])


class BuildTests(unittest.TestCase):
    def build(self):
        return assigned(buildAchievements.build(CATALOG))

    # the guide loads it with a script tag, like glossary.js, so it reads from a file:// page too
    def test_the_file_assigns_the_catalog_to_a_global(self):
        self.assertIn("window.ACHIEVEMENTS = {", buildAchievements.build(CATALOG))

    def test_the_difficulties_keep_their_order(self):
        self.assertEqual(self.build()["difficulties"], ["Beginner", "Novice"])

    def test_achievements_are_in_catalog_order(self):
        self.assertEqual([a["id"] for a in self.build()["achievements"]],
                         ["x2-chain", "x3-chain", "win-online"])

    # who tested it and where a row came from are the game's bookkeeping, not the guide's
    def test_only_what_the_guide_shows_is_published(self):
        self.assertEqual(self.build()["achievements"][2], {
            "id": "win-online", "name": "Online!", "text": "Win a ranked match",
            "category": "Online", "difficulty": "Novice", "online": True,
        })


class WriteTests(unittest.TestCase):
    def test_it_writes_guide_achievements_js_into_the_site(self):
        with tempfile.TemporaryDirectory() as folder:
            catalog = Path(folder) / "achievements.json"
            catalog.write_text(json.dumps(CATALOG))
            site = Path(folder) / "site"
            (site / "guide").mkdir(parents=True)
            buildAchievements.write(catalog, site)
            written = assigned((site / "guide" / "achievements.js").read_text())
            self.assertEqual(len(written["achievements"]), 3)

    def test_it_reads_the_catalog_from_the_game_checkout_given(self):
        with tempfile.TemporaryDirectory() as folder:
            checkout = Path(folder) / "game"
            (checkout / "docs" / "achievements").mkdir(parents=True)
            (checkout / "docs" / "achievements" / "achievements.json").write_text(json.dumps(CATALOG))
            site = Path(folder) / "site"
            (site / "guide").mkdir(parents=True)
            with mock.patch("sys.stdout", new=io.StringIO()):
                self.assertEqual(buildAchievements.main([str(checkout), str(site)]), 0)
            self.assertTrue((site / "guide" / "achievements.js").is_file())

    def test_without_both_checkouts_it_prints_the_usage(self):
        with mock.patch("sys.stderr", new=io.StringIO()) as stderr:
            self.assertEqual(buildAchievements.main([]), 2)
        self.assertIn("usage", stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
