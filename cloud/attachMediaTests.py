#!/usr/bin/env python3
"""Tests for attachMedia.py. Run with: python3 cloud/attachMediaTests.py"""
import importlib.util
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location("attachMedia", Path(__file__).with_name("attachMedia.py"))
attachMedia = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(attachMedia)

SHOT = "https://github.com/user-attachments/assets/1"
CLIP = "https://github.com/user-attachments/assets/2"


class RewriteTests(unittest.TestCase):
    def test_an_image_reference_points_at_its_upload(self):
        body = attachMedia.rewrite("Before:\n\n![the bug](./shot.png)\n", {"shot.png": SHOT})
        self.assertEqual(body, "Before:\n\n![the bug](%s)\n" % SHOT)

    def test_a_video_reference_becomes_the_bare_url_github_plays(self):
        body = attachMedia.rewrite("![](./clip.mp4)\n", {"clip.mp4": CLIP})
        self.assertEqual(body, "%s\n" % CLIP)

    def test_an_unreferenced_image_is_appended(self):
        body = attachMedia.rewrite("Text", {"shot.png": SHOT})
        self.assertEqual(body, "Text\n\n![shot.png](%s)\n" % SHOT)

    def test_an_unreferenced_video_is_appended_on_its_own_line(self):
        body = attachMedia.rewrite("Text", {"clip.mp4": CLIP})
        self.assertEqual(body, "Text\n\n%s\n" % CLIP)

    def test_a_reference_without_dot_slash_is_rewritten(self):
        body = attachMedia.rewrite("![x](shots/shot.png)", {"shots/shot.png": SHOT})
        self.assertEqual(body, "![x](%s)\n" % SHOT)

    def test_a_reference_by_file_name_matches_a_file_given_by_its_full_path(self):
        body = attachMedia.rewrite("![the bug](./shot.png)", {"/tmp/run/shots/shot.png": SHOT})
        self.assertEqual(body, "![the bug](%s)\n" % SHOT)


class ContentTypeTests(unittest.TestCase):
    def test_known_media_types(self):
        self.assertEqual(attachMedia.content_type("a.png"), "image/png")
        self.assertEqual(attachMedia.content_type("a.MP4"), "video/mp4")

    def test_other_files_are_refused(self):
        with self.assertRaises(attachMedia.AttachError):
            attachMedia.content_type("log.txt")


class RepoTests(unittest.TestCase):
    def test_a_private_repo_the_user_owns_is_accepted(self):
        attachMedia.check_repo("me/notes", {"private": True, "owner": {"login": "me"}}, "me")

    def test_the_owner_match_ignores_case(self):
        attachMedia.check_repo("Me/notes", {"private": True, "owner": {"login": "Me"}}, "me")

    def test_a_public_repo_the_user_owns_is_refused(self):
        with self.assertRaises(attachMedia.AttachError):
            attachMedia.check_repo("me/site", {"private": False, "owner": {"login": "me"}}, "me")

    def test_someone_elses_private_repo_is_refused(self):
        with self.assertRaises(attachMedia.AttachError):
            attachMedia.check_repo("other/repo", {"private": True, "owner": {"login": "other"}}, "me")

class UserTests(unittest.TestCase):
    def test_github_owner_names_the_user(self):
        self.assertEqual(attachMedia.user({"GITHUB_OWNER": "someone"}), "someone")


if __name__ == "__main__":
    unittest.main()
