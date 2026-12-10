"""Builds Esme's puzzle guide as a static site you can drop on a server.

    python3 ../panel-attack-control/guides/puzzleGuide/buildGuide.py <studyJson> <animationDir> <outputDir>

One page per puzzle set plus an overview, sharing one stylesheet, with the animations copied
alongside. That is the whole site - no build step, no server side anything, upload the directory.
A page is one set because a page should load one set: 235 clips in a single document is minutes of
downloading to read six puzzles.

The sets and their order live in guide.py. Every word said about a set or a puzzle is the game's
own: a set's description and a puzzle's help text, read from the game's puzzle file in English. The
design lives in template.html and guide.css.
"""
import csv
import html
import json
import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from guide import CATEGORIES

PUZZLE_FILE = "client/assets/default_data/puzzles/Puzzles.json"
LOCALIZATION = "client/assets/localization.csv"


def read_english_text(localization_path):
    """The game's English for every localization code."""
    with open(localization_path, encoding="utf-8") as f:
        return {row["CODE"]: row["EN"] for row in csv.DictReader(f)}


def slugify(name):
    """One path segment: lowercase, spaces and punctuation folded to single hyphens."""
    return re.sub(r"[^0-9a-z]+", "-", name.lower()).strip("-")


def get_set_path(names):
    """A set's path from the set names leading to it, the way panelAttackControl's puzzlePaths.lua
    builds it for the study and the capture: "Classic Set 1" under "Classic" is set-1."""
    parts = []
    for position, name in enumerate(names):
        if position:
            name = re.sub("^" + re.escape(names[position - 1]) + r"\s+", "", name) or name
        parts.append(slugify(name))
    return "/".join(parts)


def get_game_text(puzzles, english):
    """What the game says about each set, by set path: its descriptions and its puzzles' help
    text by number. Two sets with the same name land on one path, and are numbered through as the
    study numbers them."""
    sets = {}

    def walk(puzzle_set, names):
        names = names + [english.get(puzzle_set["Set Name"], puzzle_set["Set Name"])]
        if puzzle_set.get("Puzzles"):
            text = sets.setdefault(get_set_path(names), {"descriptions": [], "help": {}, "count": 0})
            description = english.get(puzzle_set.get("Description", ""), puzzle_set.get("Description"))
            if description:
                text["descriptions"].append(description)
            for puzzle in puzzle_set["Puzzles"]:
                text["count"] += 1
                if puzzle.get("Help Description"):
                    text["help"][text["count"]] = puzzle["Help Description"]
        for child in puzzle_set.get("Puzzle Sets", []):
            walk(child, names)

    for puzzle_set in puzzles["Puzzle Sets"]:
        walk(puzzle_set, [])
    return {path: {"descriptions": text["descriptions"], "help": text["help"]} for path, text in sets.items()}


def format_game_words(game_words):
    """The game's words as written, line breaks kept."""
    return html.escape(game_words, quote=False).replace("\n", "<br>")


def summarize_matches(report):
    """What the recorded solution scored, in the game's own shorthand."""
    out = []
    for e in report.get("events", []):
        if e["kind"] != "match":
            continue
        piece = "x%d" % e["chainCounter"] if e["chainLink"] else "+%d" % e["comboSize"]
        if e["garbage"]:
            piece += ' <span class="g">%d block</span>' % e["garbage"]
        out.append(piece)
    return " ".join(out)


def render_puzzle_card(report, help_text, has_animation, width, height, set_path, ordinal, root):
    # A puzzle is named by where it sits rather than by its place in the whole collection, so
    # inserting one into a set renumbers that set and nothing else.
    reference = f"Puzzle {ordinal}"
    # The board is shown still until someone asks for the answer. A guide that plays the solution
    # at you before you have looked at the board is not a guide, it is a spoiler.
    stem = f'{root}anim/{set_path}/{ordinal:02d}'
    still = f'{stem}.png'
    anim = f'{stem}.mp4'
    media = (f'<div class="well"><img src="{still}" width="{width}" height="{height}" '
             f'alt="the board of {reference}" loading="lazy" decoding="async"></div>'
             f'<button class="reveal" type="button">Show me the solution</button>'
             ) if has_animation else '<div class="well missing"></div>'
    # What winning means here, because it changes between sets and is never written on the board:
    # a moves puzzle is scored on the swap budget, a chain puzzle is lost the moment the board
    # settles with a matchable panel left on it, and a clear puzzle ends when the garbage is gone.
    goal = {"chain": "empty the board", "clear": "clear the garbage"}.get(report["type"])
    moves = report.get("moves") or 0
    if moves:
        goal = f'{moves} move' + ("s" if moves > 1 else "")
    swaps = len([e for e in report["events"] if e["kind"] == "swap"])
    facts = [f for f in (goal, f'{swaps} swap' + ("s" if swaps != 1 else "")) if f]
    return f'''        <figure class="puzzle{' noted' if help_text else ''}" id="puzzle-{ordinal}"
                 data-still="{still}" data-anim="{anim}">
          {media}
          <figcaption>
            <span class="num">{reference}</span>
            <span class="facts">{" · ".join(facts)}</span>
            <span class="result">{summarize_matches(report)}</span>
            {f'<p class="note">{format_game_words(help_text)}</p>' if help_text else ''}
          </figcaption>
        </figure>'''


def get_image_size(path):
    """The size of the first frame, so the page can reserve the space before it loads."""
    try:
        from PIL import Image
        with Image.open(path) as im:
            return im.size
    except Exception:
        return 300, 400


def list_set_pages():
    """Every set in the order the game gives them. A page's id is its path in the hierarchy, so
    the file lands at that path too: missions/beginner/combos.html."""
    return [(puzzle_set["path"], category, puzzle_set)
            for category in CATEGORIES for puzzle_set in category["sets"]]


def get_path_to_root(page_id):
    """How to climb from a page back to the top of the guide. missions/beginner/combos is three
    segments deep, so everything it points at is two directories up."""
    return "../" * page_id.count("/")


def split_tier_and_set(name):
    """A set name split into the tier it belongs to and its own name. Classic sets have no tier."""
    parts = name.split(" · ")
    return (parts[0], parts[1]) if len(parts) > 1 else (None, parts[0])


def render_navigation(pages, current_id, root):
    """The sidebar, nested the way the game's puzzle menu is: category, then tier, then set."""
    out, last_category, last_tier = [], None, None
    for page_id, category, puzzle_set in pages:
        if category["name"] != last_category:
            out.append(f'<div class="navgroup">{category["name"]}</div>')
            last_category, last_tier = category["name"], None
        tier, label = split_tier_and_set(puzzle_set["name"])
        if tier and tier != last_tier:
            out.append(f'<div class="navtier">{tier}</div>')
            last_tier = tier
        classes = ["deep" if tier else "shallow"] + (["here"] if page_id == current_id else [])
        out.append(f'<a href="{root}{page_id}.html" class="{" ".join(classes)}">{label}</a>')
    return "\n      ".join(out)


# a set page's solutions: the site's clips.js plays one while it is on screen, puzzles.js reveals it
SET_SCRIPTS = '  <script src="<!--SITE-->clips.js"></script>\n  <script src="<!--ROOT-->puzzles.js"></script>'


def render(template, title, nav, main, root, scripts=""):
    return (template.replace("<!--TITLE-->", title)
                    .replace("<!--NAV-->", nav)
                    .replace("<!--MAIN-->", main)
                    .replace("<!--SCRIPTS-->", scripts)
                    # where the guide's own root is, and where the site's root is one further up
                    .replace("<!--ROOT-->", root)
                    .replace("<!--SITE-->", root + "../"))


def is_animated(anim_dir, set_path, ordinal):
    stem = os.path.join(anim_dir, set_path, "%02d" % ordinal)
    return os.path.exists(stem + ".mp4") and os.path.exists(stem + ".png")


def render_set_page(pages, position, study, anim_dir, game_sets):
    page_id, category, puzzle_set = pages[position]
    root = get_path_to_root(page_id)
    set_path = puzzle_set["path"]
    by_identity = {(r["setPath"], r["ordinal"]): r for r in study}
    text = game_sets[set_path]
    cards = []
    for ordinal in range(1, puzzle_set["count"] + 1):
        exists = is_animated(anim_dir, set_path, ordinal)
        # the video is twice the still's size, and shown at the still's
        still = os.path.join(anim_dir, set_path, "%02d.png" % ordinal)
        width, height = get_image_size(still) if exists else (288, 400)
        cards.append(render_puzzle_card(by_identity[(set_path, ordinal)], text["help"].get(ordinal),
                                        exists, width, height, set_path, ordinal, root))

    if position > 0:
        previous_id, _, previous_set = pages[position - 1]
        previous = (f'<a class="prev" href="{root}{previous_id}.html">'
                    f'&larr; Back to {previous_set["name"].split(" · ")[-1]}</a>')
    else:
        previous = f'<a class="prev" href="{root}index.html">&larr; Back to the start</a>'
    if position + 1 < len(pages):
        next_id, _, next_set = pages[position + 1]
        following = (f'<a class="next" href="{root}{next_id}.html">'
                     f'Next: {next_set["name"].split(" · ")[-1]} &rarr;</a>')
    else:
        following = f'<a class="next" href="{root}index.html">That is all of them &starf;</a>'

    tier, label = split_tier_and_set(puzzle_set["name"])
    heading = label if not tier or label.startswith(tier) else f"{tier} - {label}"
    description = "".join(f"<p>{format_game_words(words)}</p>" for words in text["descriptions"])
    description = f'\n      <div class="set-description">{description}</div>' if description else ""
    main = f"""    <header class="top">
      <p class="eyebrow">{category["name"]}</p>
      <h1>{heading}</h1>
    </header>

    <section class="set">{description}
      <div class="puzzles">
{chr(10).join(cards)}
      </div>
    </section>

    <div class="pager">
      {previous}
      {following}
    </div>"""
    return page_id, heading, main


def render_overview_page(pages):
    first = pages[0][0]
    counts = []
    for category in CATEGORIES:
        total = sum(s["count"] for s in category["sets"])
        label = category["name"].lower().rstrip("s")
        counts.append(f'<li><b>{total}</b> {label} puzzles across '
                      f'{len(category["sets"])} sets</li>')
    main = f"""    <header class="top overview">
      <div class="words">
        <p class="eyebrow">A guide by Esme</p>
        <h1>Every Puzzle, Solved</h1>
        <ul class="counts">
          {chr(10).join(counts)}
        </ul>
        <p class="start"><a href="{first}.html">Start at the beginning &rarr;</a></p>
      </div>
      <div class="portrait"><img src="esme.png" alt="Esme, holding her parasol" width="576"
        height="1152"></div>
    </header>"""
    return "index", "Esme's Puzzle Guide", main


def render_pages(study, anim_dir, template, game_sets):
    pages = list_set_pages()
    written = []

    page_id, title, main = render_overview_page(pages)
    written.append((page_id, render(template, title, render_navigation(pages, None, ""), main, "")))

    for position in range(len(pages)):
        page_id, name, main = render_set_page(pages, position, study, anim_dir, game_sets)
        root = get_path_to_root(page_id)
        written.append((page_id, render(template, f"{name} - Esme's Puzzle Guide",
                                        render_navigation(pages, page_id, root), main, root, SET_SCRIPTS)))
    return written


ESME_PORTRAIT = "client/assets/default_data/characters/Esme/portrait@2x.png"


def copy_animations(anim_dir, out_dir, pages):
    """Copies the still and video of every puzzle the pages show, into an anim folder emptied of
    whatever the last build put there. Returns how many files it copied."""
    out = os.path.join(out_dir, "anim")
    shutil.rmtree(out, ignore_errors=True)
    copied = 0
    for _, _, puzzle_set in pages:
        for ordinal in range(1, puzzle_set["count"] + 1):
            if not is_animated(anim_dir, puzzle_set["path"], ordinal):
                continue
            os.makedirs(os.path.join(out, puzzle_set["path"]), exist_ok=True)
            for extension in (".mp4", ".png"):
                name = os.path.join(puzzle_set["path"], "%02d%s" % (ordinal, extension))
                shutil.copy2(os.path.join(anim_dir, name), os.path.join(out, name))
                copied += 1
    return copied


def main():
    study_path, anim_dir, out_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    study = json.load(open(study_path))
    game_sets = get_game_text(json.load(open(PUZZLE_FILE, encoding="utf-8")), read_english_text(LOCALIZATION))
    unknown = [puzzle_set["path"] for _, _, puzzle_set in list_set_pages() if puzzle_set["path"] not in game_sets]
    if unknown:
        sys.exit("guide.py has sets the game's puzzle file does not: " + ", ".join(unknown))
    copied = copy_animations(anim_dir, out_dir, list_set_pages())

    for name in ("guide.css", "puzzles.js"):
        shutil.copy2(os.path.join(HERE, name), os.path.join(out_dir, name))
    if os.path.exists(ESME_PORTRAIT):
        shutil.copy2(ESME_PORTRAIT, os.path.join(out_dir, "esme.png"))

    template = open(os.path.join(HERE, "template.html")).read()
    for page_id, page in render_pages(study, anim_dir, template, game_sets):
        target = os.path.join(out_dir, page_id + ".html")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w") as f:
            f.write(page)

    size = sum(os.path.getsize(os.path.join(here, n))
               for here, _, files in os.walk(os.path.join(out_dir, "anim")) for n in files)
    print(f"{len(list_set_pages()) + 1} pages, {copied} files in anim, {size // (1024 * 1024)} MB")


if __name__ == "__main__":
    main()
