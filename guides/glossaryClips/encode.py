#!/usr/bin/env python3
"""Turns the glossary's filmed demos into the clips the website shows.

    python3 guides/glossaryClips/encode.py --site <website checkout> [--page howToPlay|lessons] [term id ...]

Reads each term's clip in guide/glossary.js - how many board rows to keep, which frames - and
the frames panelAttackControl glossary/film wrote, and writes
images/glossary/<id>.mp4 in the website checkout, then points the term's image at it. With
--page howToPlay it does the same for the steps of guide/howToPlay.js, into images/howToPlay, and
with --page lessons for the examples of guide/lessons.js, into images/lessons.

The frames are the newest film of that term in any panelAttackControl profile, since which profile
a run lands in depends on what else was running; --frames names the capture/<page> folder instead.

H.264 video at sixty frames a second. A video rather than an animated image because Safari decodes
an animated WebP's frames as it goes, and falls behind - playing slower the more of the board moves -
where it plays a video on time; so does an animated AVIF.

Browsers smooth a video they scale up for a high density screen, whatever image-rendering asks, so
the game's 3x render is enlarged again to 6x with hard pixel edges and the page shows it at half
that: pixel for pixel on a 2x screen. An even factor also keeps each game pixel on whole 2x2 blocks,
where yuv420 keeps its colour exactly, where 3x blurred red against the dark into the panel beside it.
The term's name above the board is drawn at the enlarged size, in the website's own Oswald.
"""

import argparse
import glob
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent


def love_saves(platform, environ, home):
    """The folder holding every unfused game's save directory, where glossary/film writes its frames."""
    if platform == "darwin":
        return home / "Library/Application Support/LOVE"

    return Path(environ.get("XDG_DATA_HOME") or home / ".local/share") / "love"


LOVE_SAVES = love_saves(sys.platform, os.environ, Path.home())
PAGES = {"glossary": "guide/glossary.js", "howToPlay": "guide/howToPlay.js", "lessons": "guide/lessons.js"}
ASSIGNMENT = re.compile(r"window\.\w+ = ")
# how much of the board around the kept rows is kept too, in the game's own pixels
MARGIN = 4
PANEL = 16
DEFAULT_ROWS = 6
BOARD_ROWS = 12
# the game's own frame rate
FPS = 60
# the last frame stays up this many seconds before the clip starts again
HOLD_SECONDS = 2
UPSCALE = 2
# frames after a chain or combo card appears that the clip stops on it: risen most of the way, and not
# yet faded far from full strength, which it starts doing from its first frame
CARD_SHOWN = 10
# how long a clip that ends on the rise keeps going once the stack moves, long enough to see it move
RISE_SHOWN = 60
TITLE_FONT = HERE / "fonts" / "Oswald-Bold.ttf"
TITLE_HEIGHT = 14  # in the game's own pixels, like everything else in a frame
TITLE_BACKGROUND = (13, 13, 18)


def read_glossary(site, page="glossary"):
    text = (Path(site) / PAGES[page]).read_text()
    at = ASSIGNMENT.search(text).end()
    return text[:at], json.loads(text[at:].rstrip().rstrip(";"))


def terms(glossary):
    """Every clip's entry on a page: the glossary's terms, or How to Play's or the lessons' steps."""
    document = glossary[1]
    return ([term for category in document.get("categories", []) for term in category["terms"]]
            + [step for lesson in document.get("lessons", []) for step in lesson["steps"]])


def point_at_clips(site, sizes, page="glossary"):
    """Points every named term's image at its clip, with the size the page shows it at, and leaves
    every other term as it was."""
    head, glossary = read_glossary(site, page)
    for term in terms((head, glossary)):
        if term["id"] in sizes:
            term["image"] = "images/%s/%s.mp4" % (page, term["id"])
            term["size"] = list(sizes[term["id"]])
    (Path(site) / PAGES[page]).write_text(head + json.dumps(glossary, indent=2, ensure_ascii=False) + ";\n")


def crop_box(geometry, size, rows, lowest=1, framed=False):
    """The part of a frame holding the board's rows from the lowest kept up to the highest, across
    the board's columns - and when the frame was filmed, both its sides and the multibar beside it -
    and for the whole board what is drawn above it too, the telegraph of garbage on its way."""
    scale = geometry["scale"]
    above = geometry.get("above", 0)
    board_left = geometry.get("left", 0) + geometry["panelX"] * scale
    left = 0 if framed else board_left
    # the frame's right side is as wide as its left, the board's offset into it
    right = min(size[0], board_left + (6 * PANEL + (geometry["panelX"] if framed else 0)) * scale)

    def row_top(row):
        return above + geometry["panelY"] + (11 - row) * PANEL + geometry["displacement"]

    top = 0 if rows >= BOARD_ROWS else max(0, (row_top(rows) - MARGIN) * scale)
    bottom = min(size[1], (row_top(lowest) + PANEL) * scale)
    return left, top, right, bottom


def last_frame(clip, geometry, count):
    """Where a clip stops: where it says, or on the last chain or combo card once it has risen, or at
    the end of the film when nothing makes a card."""
    if clip.get("to") == "rise":
        rises = [e["frame"] for e in geometry.get("events", []) if e["event"] == "rise"]
        return min(count, max(rises) + RISE_SHOWN) if rises else count
    if "to" in clip:
        return clip["to"]
    cards = [e["frame"] for e in geometry.get("events", []) if e["event"][:1] in ("x", "+")]
    return min(count, max(cards) + CARD_SHOWN) if cards else count


def frame_order(count, hold=True):
    """Which frame the video shows at each of its frames: every one once, and the last for a while."""
    return list(range(count)) + [count - 1] * (HOLD_SECONDS * FPS if hold else 0)


def upscale(image):
    return image.resize((image.width * UPSCALE, image.height * UPSCALE), Image.NEAREST)


def page_size(size):
    return [size[0] // UPSCALE, size[1] // UPSCALE]


def newest_film(term_id, frames_root=None, page="glossary", saves=LOVE_SAVES):
    if frames_root:
        folder = Path(frames_root) / term_id
        return folder if folder.is_dir() else None
    films = glob.glob(str(Path(saves) / "*" / "capture" / page / term_id / "frame.json"))
    return Path(max(films, key=os.path.getmtime)).parent if films else None


def title_text(term):
    """The term's name as the clip shows it: capitals, and without the other name a title gives in
    brackets."""
    return term["title"].split(" (")[0].upper()


def with_title(image, text, scale):
    """The board under a strip carrying the term's name in the website's heading font."""
    height = TITLE_HEIGHT * scale
    out = Image.new("RGB", (image.width, image.height + height), TITLE_BACKGROUND)
    out.paste(image, (0, height))
    font = ImageFont.truetype(str(TITLE_FONT), height * 3 // 5)
    ImageDraw.Draw(out).text((image.width // 2, height // 2), text, font=font, fill=(255, 255, 255), anchor="mm")
    return out


def encode_term(site, term, folder, page="glossary"):
    clip = term.get("clip", {})
    geometry = json.loads((folder / "frame.json").read_text())
    files = sorted(folder.glob("[0-9]*.png"))
    files = files[clip.get("from", 0):last_frame(clip, geometry, len(files))]
    if not files:
        return None
    frames = []
    title = title_text(term)
    for path in files:
        image = Image.open(path).convert("RGB")
        image = image.crop(crop_box(geometry, image.size, clip.get("rows", DEFAULT_ROWS), clip.get("lowest", 1),
                                    clip.get("frame", False)))
        frames.append(with_title(upscale(image), title, geometry["scale"] * UPSCALE))

    out = Path(site) / "images" / page / ("%s.mp4" % term["id"])
    out.parent.mkdir(parents=True, exist_ok=True)
    width, height = frames[0].size
    # yuv420 rather than 4:4:4, which Safari and Firefox do not play
    ffmpeg = subprocess.Popen(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (width, height),
         "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "veryslow", "-tune", "animation", "-crf", "17",
         "-profile:v", "high", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-an", str(out)],
        stdin=subprocess.PIPE)
    for index in frame_order(len(frames), clip.get("hold", True)):
        ffmpeg.stdin.write(frames[index].tobytes())
    ffmpeg.stdin.close()
    if ffmpeg.wait() != 0:
        raise RuntimeError("ffmpeg could not encode " + term["id"])
    old = out.with_suffix(".webp")
    if old.exists():
        old.unlink()
    return out, len(frames), out.stat().st_size, frames[0].size


def main(argv):
    parser = argparse.ArgumentParser(description="Encode the filmed demos of the glossary, How to Play or the lessons as clips")
    parser.add_argument("--site", required=True, help="the website checkout, the folder guide.html is in")
    parser.add_argument("--page", choices=sorted(PAGES), default="glossary", help="the page whose clips to encode")
    parser.add_argument("--frames", help="the capture/<page> folder to read, the newest film of each term by default")
    parser.add_argument("ids", nargs="*", help="only these terms")
    options = parser.parse_args(argv)

    encoded = {}
    for term in terms(read_glossary(options.site, options.page)):
        if "clip" not in term or (options.ids and term["id"] not in options.ids):
            continue
        folder = newest_film(term["id"], options.frames, options.page)
        if folder is None:
            print("%-20s not filmed yet: run panelAttackControl glossary/film --page=%s --term=%s"
                  % (term["id"], options.page, term["id"]))
            continue
        result = encode_term(options.site, term, folder, options.page)
        if result:
            path, count, size, dimensions = result
            print("%-20s %4d frames %5d KB  %dx%d" % (term["id"], count, size // 1024, *dimensions))
            encoded[term["id"]] = page_size(dimensions)
    point_at_clips(options.site, encoded, options.page)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
