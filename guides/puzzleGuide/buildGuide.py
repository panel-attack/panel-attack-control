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
import csv, html, json, os, re, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from guide import CATEGORIES

PUZZLE_FILE = "client/assets/default_data/puzzles/Puzzles.json"
LOCALIZATION = "client/assets/localization.csv"


def englishText(localizationPath):
    """The game's English for every localization code."""
    with open(localizationPath, encoding="utf-8") as f:
        return {row["CODE"]: row["EN"] for row in csv.DictReader(f)}


def slug(name):
    """One path segment: lowercase, spaces and punctuation folded to single hyphens."""
    return re.sub(r"[^0-9a-z]+", "-", name.lower()).strip("-")


def setPath(names):
    """A set's path from the set names leading to it, the way panelAttackControl's puzzlePaths.lua
    builds it for the study and the capture: "Classic Set 1" under "Classic" is set-1."""
    parts = []
    for position, name in enumerate(names):
        if position:
            name = re.sub("^" + re.escape(names[position - 1]) + r"\s+", "", name) or name
        parts.append(slug(name))
    return "/".join(parts)


def gameText(puzzles, english):
    """What the game says about each set, by set path: its descriptions and its puzzles' help
    text by number. Two sets with the same name land on one path, and are numbered through as the
    study numbers them."""
    sets = {}

    def walk(puzzleSet, names):
        names = names + [english.get(puzzleSet["Set Name"], puzzleSet["Set Name"])]
        if puzzleSet.get("Puzzles"):
            text = sets.setdefault(setPath(names), {"descriptions": [], "help": {}, "count": 0})
            description = english.get(puzzleSet.get("Description", ""), puzzleSet.get("Description"))
            if description:
                text["descriptions"].append(description)
            for puzzle in puzzleSet["Puzzles"]:
                text["count"] += 1
                if puzzle.get("Help Description"):
                    text["help"][text["count"]] = puzzle["Help Description"]
        for child in puzzleSet.get("Puzzle Sets", []):
            walk(child, names)

    for puzzleSet in puzzles["Puzzle Sets"]:
        walk(puzzleSet, [])
    return {path: {"descriptions": text["descriptions"], "help": text["help"]} for path, text in sets.items()}


def asHtml(gameWords):
    """The game's words as written, line breaks kept."""
    return html.escape(gameWords, quote=False).replace("\n", "<br>")


def matchSummary(report):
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


def puzzleCard(report, helpText, hasAnim, width, height, setPath, ordinal, root):
    # A puzzle is named by where it sits rather than by its place in the whole collection, so
    # inserting one into a set renumbers that set and nothing else.
    reference = f"Puzzle {ordinal}"
    # The board is shown still until someone asks for the answer. A guide that plays the solution
    # at you before you have looked at the board is not a guide, it is a spoiler.
    stem = f'{root}anim/{setPath}/{ordinal:02d}'
    still = f'{stem}.png'
    anim = f'{stem}.mp4'
    media = (f'<div class="well"><img src="{still}" width="{width}" height="{height}" '
             f'alt="the board of {reference}" loading="lazy" decoding="async"></div>'
             f'<button class="reveal" type="button">Show me the solution</button>'
             ) if hasAnim else '<div class="well missing"></div>'
    # What winning means here, because it changes between sets and is never written on the board:
    # a moves puzzle is scored on the swap budget, a chain puzzle is lost the moment the board
    # settles with a matchable panel left on it, and a clear puzzle ends when the garbage is gone.
    goal = {"chain": "empty the board", "clear": "clear the garbage"}.get(report["type"])
    moves = report.get("moves") or 0
    if moves:
        goal = f'{moves} move' + ("s" if moves > 1 else "")
    swaps = len([e for e in report["events"] if e["kind"] == "swap"])
    facts = [f for f in (goal, f'{swaps} swap' + ("s" if swaps != 1 else "")) if f]
    return f'''        <figure class="puzzle{' noted' if helpText else ''}" id="puzzle-{ordinal}"
                 data-still="{still}" data-anim="{anim}">
          {media}
          <figcaption>
            <span class="num">{reference}</span>
            <span class="facts">{" · ".join(facts)}</span>
            <span class="result">{matchSummary(report)}</span>
            {f'<p class="note">{asHtml(helpText)}</p>' if helpText else ''}
          </figcaption>
        </figure>'''


def imageSize(path):
    """The size of the first frame, so the page can reserve the space before it loads."""
    try:
        from PIL import Image
        with Image.open(path) as im:
            return im.size
    except Exception:
        return 300, 400


def setPages():
    """Every set in the order the game gives them. A page's id is its path in the hierarchy, so
    the file lands at that path too: missions/beginner/combos.html."""
    return [(puzzleSet["path"], category, puzzleSet)
            for category in CATEGORIES for puzzleSet in category["sets"]]


def rootFrom(pageId):
    """How to climb from a page back to the top of the guide. missions/beginner/combos is three
    segments deep, so everything it points at is two directories up."""
    return "../" * pageId.count("/")


def tierAndSet(name):
    """A set name split into the tier it belongs to and its own name. Classic sets have no tier."""
    parts = name.split(" · ")
    return (parts[0], parts[1]) if len(parts) > 1 else (None, parts[0])


def navigation(pages, currentId, root):
    """The sidebar, nested the way the game's puzzle menu is: category, then tier, then set."""
    out, lastCategory, lastTier = [], None, None
    for pageId, category, puzzleSet in pages:
        if category["name"] != lastCategory:
            out.append(f'<div class="navgroup">{category["name"]}</div>')
            lastCategory, lastTier = category["name"], None
        tier, label = tierAndSet(puzzleSet["name"])
        if tier and tier != lastTier:
            out.append(f'<div class="navtier">{tier}</div>')
            lastTier = tier
        classes = ["deep" if tier else "shallow"] + (["here"] if pageId == currentId else [])
        out.append(f'<a href="{root}{pageId}.html" class="{" ".join(classes)}">{label}</a>')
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


def animated(animDir, setPath, ordinal):
    stem = os.path.join(animDir, setPath, "%02d" % ordinal)
    return os.path.exists(stem + ".mp4") and os.path.exists(stem + ".png")


def setPage(pages, position, study, animDir, gameSets):
    pageId, category, puzzleSet = pages[position]
    root = rootFrom(pageId)
    setPath = puzzleSet["path"]
    byIdentity = {(r["setPath"], r["ordinal"]): r for r in study}
    text = gameSets[setPath]
    cards = []
    for ordinal in range(1, puzzleSet["count"] + 1):
        exists = animated(animDir, setPath, ordinal)
        # the video is twice the still's size, and shown at the still's
        still = os.path.join(animDir, setPath, "%02d.png" % ordinal)
        width, height = imageSize(still) if exists else (288, 400)
        cards.append(puzzleCard(byIdentity[(setPath, ordinal)], text["help"].get(ordinal),
                                exists, width, height, setPath, ordinal, root))

    previous = f'<a class="prev" href="{root}{pages[position - 1][0]}.html">&larr; Back to {pages[position - 1][2]["name"].split(" · ")[-1]}</a>' if position > 0 else f'<a class="prev" href="{root}index.html">&larr; Back to the start</a>'
    following = f'<a class="next" href="{root}{pages[position + 1][0]}.html">Next: {pages[position + 1][2]["name"].split(" · ")[-1]} &rarr;</a>' if position + 1 < len(pages) else f'<a class="next" href="{root}index.html">That is all of them &starf;</a>'

    tier, label = tierAndSet(puzzleSet["name"])
    heading = label if not tier or label.startswith(tier) else f"{tier} - {label}"
    description = "".join(f"<p>{asHtml(words)}</p>" for words in text["descriptions"])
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
    return pageId, heading, main


def overviewPage(pages):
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


def build(study, animDir, outDir, template, gameSets):
    pages = setPages()
    written = []

    pageId, title, main = overviewPage(pages)
    written.append((pageId, render(template, title, navigation(pages, None, ""), main, "")))

    for position in range(len(pages)):
        pageId, name, main = setPage(pages, position, study, animDir, gameSets)
        root = rootFrom(pageId)
        written.append((pageId, render(template, f"{name} - Esme's Puzzle Guide",
                                       navigation(pages, pageId, root), main, root, SET_SCRIPTS)))
    return written


ESME_PORTRAIT = "client/assets/default_data/characters/Esme/portrait@2x.png"


def copyAnimations(animDir, outDir, pages):
    """Copies the still and video of every puzzle the pages show, into an anim folder emptied of
    whatever the last build put there. Returns how many files it copied."""
    out = os.path.join(outDir, "anim")
    shutil.rmtree(out, ignore_errors=True)
    copied = 0
    for _, _, puzzleSet in pages:
        for ordinal in range(1, puzzleSet["count"] + 1):
            if not animated(animDir, puzzleSet["path"], ordinal):
                continue
            os.makedirs(os.path.join(out, puzzleSet["path"]), exist_ok=True)
            for extension in (".mp4", ".png"):
                name = os.path.join(puzzleSet["path"], "%02d%s" % (ordinal, extension))
                shutil.copy2(os.path.join(animDir, name), os.path.join(out, name))
                copied += 1
    return copied


def main():
    studyPath, animDir, outDir = sys.argv[1], sys.argv[2], sys.argv[3]
    study = json.load(open(studyPath))
    gameSets = gameText(json.load(open(PUZZLE_FILE, encoding="utf-8")), englishText(LOCALIZATION))
    unknown = [puzzleSet["path"] for _, _, puzzleSet in setPages() if puzzleSet["path"] not in gameSets]
    if unknown:
        sys.exit("guide.py has sets the game's puzzle file does not: " + ", ".join(unknown))
    copied = copyAnimations(animDir, outDir, setPages())

    for name in ("guide.css", "puzzles.js"):
        shutil.copy2(os.path.join(HERE, name), os.path.join(outDir, name))
    if os.path.exists(ESME_PORTRAIT):
        shutil.copy2(ESME_PORTRAIT, os.path.join(outDir, "esme.png"))

    template = open(os.path.join(HERE, "template.html")).read()
    for pageId, page in build(study, animDir, outDir, template, gameSets):
        target = os.path.join(outDir, pageId + ".html")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w") as f:
            f.write(page)

    size = sum(os.path.getsize(os.path.join(here, n))
               for here, _, files in os.walk(os.path.join(outDir, "anim")) for n in files)
    print(f"{len(setPages()) + 1} pages, {copied} files in anim, {size // (1024 * 1024)} MB")


if __name__ == "__main__":
    main()
