"""Builds Esme's puzzle guide as a static site you can drop on a server.

    python3 ../panel-attack-control/puzzleGuide/buildGuide.py <studyJson> <animationDir> <outputDir>

One page per puzzle set plus an overview, sharing one stylesheet, with the animations copied
alongside. That is the whole site - no build step, no server side anything, upload the directory.
A page is one set because a page should load one set: 235 clips in a single document is minutes of
downloading to read six puzzles.

The writing lives in guide.py: an intro for every set saying what it teaches, and a note on the
puzzles that introduce something the one before them did not. The design lives in template.html
and guide.css.
"""
import json, os, shutil, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from guide import CATEGORIES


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


def puzzleCard(report, note, hasAnim, width, height, setPath, ordinal, root):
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
    return f'''        <figure class="puzzle{' noted' if note else ''}" id="puzzle-{ordinal}"
                 data-still="{still}" data-anim="{anim}">
          {media}
          <figcaption>
            <span class="num">{reference}</span>
            <span class="facts">{" · ".join(facts)}</span>
            <span class="result">{matchSummary(report)}</span>
            {f'<p class="note">{note}</p>' if note else ''}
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


def setPage(pages, position, study, animDir):
    pageId, category, puzzleSet = pages[position]
    root = rootFrom(pageId)
    setPath = puzzleSet["path"]
    byIdentity = {(r["setPath"], r["ordinal"]): r for r in study}
    cards = []
    for ordinal in range(1, puzzleSet["count"] + 1):
        exists = animated(animDir, setPath, ordinal)
        # the video is twice the still's size, and shown at the still's
        still = os.path.join(animDir, setPath, "%02d.png" % ordinal)
        width, height = imageSize(still) if exists else (288, 400)
        cards.append(puzzleCard(byIdentity[(setPath, ordinal)], puzzleSet["notes"].get(ordinal),
                                exists, width, height, setPath, ordinal, root))

    previous = f'<a class="prev" href="{root}{pages[position - 1][0]}.html">Back to {pages[position - 1][2]["name"].split(" · ")[-1]}</a>' if position > 0 else f'<a class="prev" href="{root}index.html">Back to the start</a>'
    following = f'<a class="next" href="{root}{pages[position + 1][0]}.html">Next: {pages[position + 1][2]["name"].split(" · ")[-1]} &rarr;</a>' if position + 1 < len(pages) else f'<a class="next" href="{root}index.html">That is all of them &starf;</a>'

    heading = " - ".join(p for p in tierAndSet(puzzleSet["name"]) if p)
    main = f"""    <header class="top">
      <p class="eyebrow">{category["name"]}</p>
      <h1>{heading}</h1>
    </header>

    <section class="set">
      <div class="esme"><p>{puzzleSet["intro"]}</p></div>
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
        <p class="lede">Hello! Every puzzle the game ships with is in here, in the order it gives
          them to you, and every one of them can show you its solution being played.</p>
        <p>Watch a solution, click it to pause, then go and try the board yourself - nothing moves
          while you think, so there is no such thing as too slow. I explain each idea once, on the puzzle
          that first needs it, and after that I trust you with it.</p>
        <ul class="counts">
          {chr(10).join(counts)}
        </ul>
        <p class="start"><a href="{first}.html">Start at the beginning &rarr;</a></p>
        <p class="sparkle">Sparkle time!</p>
      </div>
      <div class="portrait"><img src="esme.png" alt="Esme, holding her parasol" width="576"
        height="1152"></div>
    </header>"""
    return "index", "Esme's Puzzle Guide", main


def build(study, animDir, outDir, template):
    pages = setPages()
    written = []

    pageId, title, main = overviewPage(pages)
    written.append((pageId, render(template, title, navigation(pages, None, ""), main, "")))

    for position in range(len(pages)):
        pageId, name, main = setPage(pages, position, study, animDir)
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
    copied = copyAnimations(animDir, outDir, setPages())

    for name in ("guide.css", "puzzles.js"):
        shutil.copy2(os.path.join(HERE, name), os.path.join(outDir, name))
    if os.path.exists(ESME_PORTRAIT):
        shutil.copy2(ESME_PORTRAIT, os.path.join(outDir, "esme.png"))

    template = open(os.path.join(HERE, "template.html")).read()
    for pageId, html in build(study, animDir, outDir, template):
        target = os.path.join(outDir, pageId + ".html")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w") as f:
            f.write(html)

    size = sum(os.path.getsize(os.path.join(here, n))
               for here, _, files in os.walk(os.path.join(outDir, "anim")) for n in files)
    print(f"{len(setPages()) + 1} pages, {copied} files in anim, {size // (1024 * 1024)} MB")


if __name__ == "__main__":
    main()
