"""Turns the frames the game drew into one animation per puzzle.

Reads the frames the puzzle capture wrote under capture/ in love's save directory
and writes one video per puzzle, and a still of its starting board beside it. Override the input
with PUZZLE_FRAMES and the output with PUZZLE_ANIM.

H.264 video at sixty frames a second rather than an animated image: Safari decodes an animated WebP
or AVIF as it goes and falls behind, playing slower the more of the board moves, where it plays a
video on time. Browsers smooth a video they scale up for a high density screen whatever
image-rendering asks, so the game's 3x render is enlarged again to 6x with hard pixel edges and the
page shows it at the still's size: pixel for pixel on a 2x screen. An even factor also keeps each
game pixel on whole 2x2 blocks, where yuv420 keeps its colour exactly.
"""
import glob
import json
import os
import subprocess
import sys

from PIL import Image


def get_frames_folder(platform, environ, home):
    """Where the puzzle capture writes its frames: capture/ in love's save directory."""
    if platform == "darwin":
        saves = os.path.join(home, "Library/Application Support/LOVE")
    else:
        saves = os.path.join(environ.get("XDG_DATA_HOME") or os.path.join(home, ".local/share"), "love")
    return os.path.join(saves, "Panel Attack", "capture")


SAVE = os.environ.get("PUZZLE_FRAMES") or get_frames_folder(sys.platform, os.environ, os.path.expanduser("~"))
OUT = os.environ.get("PUZZLE_ANIM", os.path.join(os.getcwd(), "puzzleAnimations"))
os.makedirs(OUT, exist_ok=True)

SCALE = 3            # the game rendered at 3x
PANEL = 16
ROW = PANEL * SCALE  # one panel row in captured pixels
FPS = 60
UPSCALE = 2
# the solved board stays up this many seconds before the solution plays again
HOLD_SECONDS = 2


def find_content_top(imgs):
    """The highest pixel row a panel ever reaches. The cursor - a white outline with a black
    shadow, sitting on an empty board - is not a panel and does not count."""
    bg = imgs[0].getpixel((imgs[0].width // 2, 34))
    top = imgs[0].height
    for im in imgs:
        px = im.load()
        for y in range(26, im.height - 26):
            for x in range(30, im.width - 30, 4):
                p = px[x, y]
                if min(p) > 150 or max(p) < 40:
                    continue
                if abs(p[0]-bg[0]) + abs(p[1]-bg[1]) + abs(p[2]-bg[2]) > 40:
                    top = min(top, y)
                    break
            if top <= y:
                break
    return top


# What the solution did, by puzzle number, so a clip can be cut to the part where something is
# happening. Without it the clips run for as long as the recording did, which includes however long
# the player sat looking at the finished board - and the cursor blinks the whole time, so nothing
# about the picture says the puzzle is over.
STUDY = os.environ.get("PUZZLE_STUDY")
LIVE = {}
if STUDY and os.path.exists(STUDY):
    for report in json.load(open(STUDY)):
        frames = [e["frame"] for e in report.get("events", [])]
        if frames:
            # keyed the way the frames are stored: missions/advanced/shogun/03
            LIVE["%s/%02d" % (report["setPath"], report["ordinal"])] = (min(frames), max(frames))

LEAD = 12     # frames of the untouched board before the first thing happens
TAIL = 60     # frames after the last one, so the final cascade finishes on screen


def get_live_range(folder, count):
    """Which frames of this recording to keep."""
    if folder not in LIVE:
        return 0, count - 1
    first, last = LIVE[folder]
    # a recording can be shorter than the study says if it was cut short, so the window is clamped
    # to what is actually on disk rather than trusted
    first = min(max(0, first - LEAD), max(0, count - 1))
    return first, max(first, min(count - 1, last + TAIL))


def get_crop_box(geometry, size, top):
    """The board's six columns, from the top given down to under its bottom row: the frame and the
    wall under the board are not filmed, and a sliver of where they would be reads as board."""
    scale = geometry["scale"]
    left = geometry["panelX"] * scale
    right = min(size[0], left + 6 * PANEL * scale)
    # displacement is a whole row at rest and counts down as the board rises
    bottom = min(size[1], (geometry["panelY"] + 11 * PANEL + geometry["displacement"]) * scale)
    return left, top, right, bottom


def upscale(image):
    return image.resize((image.width * UPSCALE, image.height * UPSCALE), Image.NEAREST)


def get_frame_order(count):
    """Which frame the video shows at each of its frames: every one once, and the last for a while."""
    return list(range(count)) + [count - 1] * (HOLD_SECONDS * FPS)


def get_clip_path(folder):
    return os.path.join(OUT, folder + ".mp4")


def encode(frames, path):
    width, height = frames[0].size
    # yuv420 rather than 4:4:4, which Safari and Firefox do not play
    ffmpeg = subprocess.Popen(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (width, height),
         "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "veryslow", "-tune", "animation", "-crf", "17",
         "-profile:v", "high", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-an", path],
        stdin=subprocess.PIPE)
    for index in get_frame_order(len(frames)):
        ffmpeg.stdin.write(frames[index].tobytes())
    ffmpeg.stdin.close()
    if ffmpeg.wait() != 0:
        raise RuntimeError("ffmpeg could not encode " + path)


def build_animation(folder, headroom=1, max_frames=1500):
    files = sorted(glob.glob(os.path.join(SAVE, folder, "[0-9]*.png")))
    if not files:
        return None
    geometry = json.load(open(os.path.join(SAVE, folder, "frame.json")))
    first, last = get_live_range(folder, len(files))
    # The cap is there to bound how many frames are held in memory at once, so it applies to the
    # part of the recording being kept rather than to the front of the file list. Taken off the
    # front it truncates by wall clock instead of by content, and a solution whose first swap comes
    # after the cap - someone sat looking at the board for twenty seconds - is cut down to the one
    # frame before they moved.
    imgs = [Image.open(f).convert("RGB") for f in files[first:last + 1][:max_frames]]
    if not imgs:
        return None
    box = get_crop_box(geometry, imgs[0].size, max(0, find_content_top(imgs) - ROW * headroom))
    stills = [im.crop(box) for im in imgs]
    frames = [upscale(im) for im in stills]

    path = get_clip_path(folder)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    encode(frames, path)
    stills[0].save(os.path.join(OUT, folder + ".png"))
    return path, len(frames), os.path.getsize(path), frames[0].size


def list_recordings():
    """Every directory of frames under the capture root, named by its path relative to it."""
    out = []
    for here, _, files in os.walk(SAVE):
        if any(f.endswith(".png") for f in files):
            out.append(os.path.relpath(here, SAVE))
    return sorted(out)


if __name__ == "__main__":
    folders = sys.argv[1:] or list_recordings()
    total = 0
    for f in folders:
        if not os.path.isdir(os.path.join(SAVE, f)):
            continue
        r = build_animation(f)
        if r:
            total += r[2]
            print(f"{f:58s} {r[1]:4d} frames {r[2]//1024:5d} KB  {r[3]}")
    print(f"total {total//1024} KB")
