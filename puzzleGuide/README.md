# The puzzle guide pipeline

Four steps, three of them long. Everything here works off the puzzles that ship with the game, so
it needs no state beyond a game checkout. Every command below is run from the root of one, with this
repository beside it.

## 1. Study the recorded solutions

    panelAttackControl puzzles/study

Runs the game's `client/src/debug/puzzleStudy.lua` and writes a JSON report, `puzzleStudy.json` at
the checkout root.

Replays all 235 shipped solutions through the engine at level 10 - the level they were recorded at
and the one the game forces on playback - and writes what each one did: the starting board, every
swap with its frame and position, every match with its size, chain link and garbage, and a board
snapshot at each of those moments. This is the file everything else is measured from.

## 2. Film them

    panelAttackControl puzzles/capture

Plays each solution into a real client match and saves every frame the game draws - the board
without its frame or the wall under it, and where its cells sit in `frame.json` - at 60 frames a
second, into `capture/<set path>/NN/` in the save directory the command prints - `capture/missions/advanced/
shogun/03/` for the third puzzle of Shogun. A puzzle is named by the sets it sits in and its
number inside the last of them, never by its position in the whole collection, so adding a
puzzle to a set renumbers that set and leaves every other one alone. `puzzlePaths.lua` builds
those paths and both the study and the capture use it, so their names cannot drift apart.
It takes about forty minutes and writes a few gigabytes, which is why it is a separate step. `--set=`
with a set name fragment films only part of the collection, such as `Advanced / Shogun`, and `--one`
limits it to the first puzzle of each set.

The portrait and the combo cards are not drawn: they are the most eye catching thing in a frame and
neither is the technique.

## 3. Turn the frames into animations

    PUZZLE_STUDY=puzzleStudy.json python3 ../panel-attack-control/puzzleGuide/animate.py

Writes one video per puzzle, and a still of its starting board beside it, into `./puzzleAnimations`
(override with `PUZZLE_ANIM`), from the frames under `PUZZLE_FRAMES` - the `capture` folder in the
save directory step 2 printed. Cut to the board's own cells - the capture leaves out the frame and the wall - and to the part of the recording where
something is happening, with the solved board held two seconds before it loops. Pass folder names
to encode only some of them.

H.264 at sixty frames a second, enlarged to twice the game's 3x render with hard pixel edges and
shown by the page at the still's size. An animated image would be lossless, but Safari decodes one
as it goes and plays it slower than real time the more of the board moves; and a browser smooths a
video it scales up for a high density screen, so the video carries the screen's pixels itself.

## 4. Build the guide

    python3 ../panel-attack-control/puzzleGuide/buildGuide.py puzzleStudy.json ./puzzleAnimations ./guideOut

Writes `guideOut/index.html`, a page per set beside it, and copies the videos and stills of the
puzzles the pages show into `guideOut/anim/`, emptied first. That is the whole site: no build step,
no server side anything, upload the directory. It goes in the website's `puzzles/` folder, since a
set page plays its solutions with the website's `clips.js`. The writing lives in `guide.py`
- an intro for every set saying what it teaches, and a note only on the puzzles that introduce
something the one before them did not - and the design in `template.html`, `guide.css` and `puzzles.js`.

## Writing more of it

`reference.md` holds what the writing is built on: the game's own glossary, so a set intro calls a
thing what the game calls it, who Esme is, so it stays her voice, and the four rules the notes
follow.

`inventory.py` prints every puzzle in one line - what winning means on it, how many swaps the
solution spent, what it scored, and the board it starts from:

    python3 ../panel-attack-control/puzzleGuide/inventory.py puzzleStudy.json "Novice / Earthquake"

Reading a set that way is how you tell which puzzles are the one before it with the panels moved -
those want no note - from the ones that introduce something.
