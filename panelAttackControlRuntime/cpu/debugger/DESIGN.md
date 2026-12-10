# CPU debugger

One window for watching any CPU game or puzzle the way a replay is watched: pick it from a tree on the left, see up to
three runs side by side, pause, step, rewind to any frame, read the CPU's plans when paused, and cut a puzzle from the
paused board into the agent's queue.

Opened with `panelAttackControl cpu/debugger --cpu=<folder>` (own game) or `panelAttackControl run --queue cpu/debugger
--cpu=<folder>` (shared game), where `--cpu` names the working copy's folder under `common/engine/computerPlayers`,
`StateBasedCPU` for the state-based CPU; there is no default. Everything lives in
`panelAttackControlRuntime/cpu/debugger/` and the one script `scripts/cpu/debugger.lua`. The game names nothing of the
tool: the state-based CPU hands its ranked plans to whatever observes it.

Two things it reads live outside the game checkout, each named by an environment variable that panelAttackControl
fills in when it is unset:

- `CPU_LEAGUE`: a checkout of the CPU league, for the sealed champion. By default `panel-attack-cpu-league` beside this
  repository. The league's series results are read from `panel-attack-league/results` in LÖVE's save folder, or from
  `CPU_LEAGUE_RESULTS` when set.
- `HILLCLIMB_SEEDS`: the hill climb's seed log, a TSV whose keep tests' seeds fill Vs battle. By default
  `hillclimb/seeds.tsv` beside this repository. Without either file, those branches of the tree are empty.

## Screen

```
+-------------------+--------------------------------------------------------------+
| Missions          |  [ You ]          [ Modem-36 ]        [ Working copy ]       |
|   Built In        |  +--------+       +--------+          +--------+             |
|     beginner ...  |  | stack  |       | stack  |          | stack  |  plan panel |
|   CPU             |  |        |       | arrows |          | arrows |  (paused)   |
|     bridge        |  +--------+       +--------+          +--------+             |
|     firstBlock >  |    solved f412      lost f900           recording 61%         |
| Challenge mode    |                                                              |
|   Difficulty 6    |                                                              |
|     Stage 1 ...   +--------------------------------------------------------------+
| Vs battle         | |< <  || > >>  speed 1x   frame 1234 / 3010   [====|-----]   |
| Vs self / TA / Tr | [Re-run working copy]  [Cut puzzle]  [Save my run as solution] |
| Online replays    |                                                              |
+-------------------+--------------------------------------------------------------+
```

## Tree

- **Missions > Built In**: puzzle sets as the game nests them; a leaf opens that puzzle.
- **Missions > CPU**: the sets of the game checkout's `client/tests/StateBasedCPUMissions/BuiltMissions.json`
  (categories); a leaf opens that puzzle.
- **Challenge mode**: Difficulty 1-8 > Stage > Game; a leaf opens the stage on that game's seed: every game number the
  league's climb can reach it on after losses, and the seeds mode's games.
- **Vs battle**: Keep-test seeds (`cpuRun.getSeed`, 480 in pages of 60) and each league series file > game; a leaf opens
  working copy vs champion on that seed (series: the two entries, seats as played).
- **Vs self / Time attack / Training**: league seeds; a leaf opens that game.
- **Online replays**: show matches and lobby sets, by pairing > date; a leaf opens the saved replay file.

Leaves show a badge once run: solved/lost per track. Missions > CPU is the set the working copy is expected to pass in
full.

## Tracks

A track is one run of the open item by one participant: **You** (played live, recorded), **Champion** (the league's
sealed champion, seated automatically as an untracked `<Name><n>` folder), **Working copy** (the checkout's folder that
`--cpu` names). Puzzles and solo modes show all three; vs battle is one two-stack match (working copy vs champion);
online replays are one recorded match.

- A CPU track is recorded headless when the item opens, a slice of frames per update so the window stays live; playback
  can follow the recording as it grows. Recording keeps the match replay (inputs), the plan record for every frame, and
  keyframes of engine state.
- Playback replays the inputs; the CPU is not run again. Seek to any frame restores the nearest keyframe and simulates
  forward, so rewind is full, not limited to the 245-frame rollback ring.
- All tracks share one timeline: pause, step, speed (-8x..16x), and scrub move every track to the same frame.
- **Re-run working copy** reloads the working copy's Lua and records its track again, for seeing a fix without
  restarting.
- **Save my run as solution** writes your recorded inputs as the puzzle's `Solution`, only once your run is over and
  solved, and only when it also solves the puzzle played back the way `cpu/missions` plays solutions.
- Clicking your stack after your run is over builds your track again for another go; cutting, saving and re-running wait
  while you play.

## Plan view (paused, on a CPU track)

- The queued route as numbered swap arrows on the stack, cursor path included.
- The board the plan claims it leads to, as a ghost beside the stack.
- Every plan ranked at that decision: finder name, moves, garbage/chain/combo, the pick marked, why it won.
- Mode, the block on its way (size, column, frames), stop time, frames in hand.

Recorded per frame during the CPU run from the state-based CPU's state and the plans it ranks, through its observer or,
on a CPU from before the observer, its alternatives listener; boards are stored as snapshots, never as pooled board
references.

## Cut puzzle and the agent's queue

**Cut puzzle** on a paused frame writes a draft to `cpu/useCases/queue/<time>-<slug>.json`: the puzzle (board, rising
rows, revealed rows, garbage queue and drop columns, stop/shake, cursor), the source item and frame, which track it was
cut from, and a note typed in the debugger. An agent session working with the reviewer watches that folder and picks
each draft up as it lands.

A draft is finished when the reviewer and the agent agree on the puzzle and its category, it is in that set of
`BuiltMissions.json` (so it appears under Missions > CPU), and the reviewer has played it in the debugger and saved
their run as its solution. The working copy is then expected to pass every CPU mission.

## Working the queue

For the agent session working with the reviewer. Drafts are in `panelAttackControlRuntime/cpu/useCases/queue/`, oldest
first by name; each is one JSON file (`PuzzleQueue.listDrafts`/`readDraft` read them).

### The draft file

Named `<yyyymmdd-hhmmss>-<slug>.json`, the slug made from the item's tree id, e.g.
`20261003-141502-challenge-6-3-3.json`. `puzzle` uses the keys of a Version 3 puzzle file so it can be pasted into a set
of `BuiltMissions.json`; `incoming` carries what the format has no keys for.

```json
{
  "Version": 1,
  "createdAt": "2026-10-03T14:15:02",
  "slug": "challenge-6-3-3",
  "note": "typed in the debugger",
  "status": "draft",
  "source": {"kind": "challenge", "itemId": "challenge/6/3/3", "title": "Difficulty 6 stage 3", "frame": 1234,
             "clock": 1180, "seat": 1, "track": "working", "trackName": "Working copy"},
  "puzzle": {"Puzzle Type": "clear", "StartTiming": "First Input", "Moves": 0, "Stop": 40, "Shake": 0,
             "Stack": "...", "CursorStartLeft": {"Column": 3, "Row": 6}, "PanelBuffer": "rising rows",
             "GarbagePanelBuffer": "revealed rows", "GarbageDropColumns": [1]},
  "incoming": [{"width": 6, "height": 2, "isChain": true, "isMetal": false, "where": "transit", "earned": -30,
                "arrives": 90}],
  "warnings": ["pre-stop 12 is left out; stop + pre-stop is 52"]
}
```

`status` moves draft -> agreed (category set) -> added (in a BuiltMissions set) -> solved (the reviewer's run saved as
its Solution).

**Reading a draft.**
- `note` is what the reviewer typed when they cut it: the question to answer first.
- `source` says where it came from: the tree id (`itemId`, open it with `panelAttackControl cpu/debugger --cpu=<folder>
  --open=<itemId>`), the timeline `frame` and the stack's `clock`, the `track` and `seat` it was cut from, and the seed,
  difficulty and stage, series game or replay file that rebuild the game.
- `puzzle` holds Version 3 puzzle keys, ready to go into a set:
  - the board, `PanelBuffer` (row 0 and the next rows to rise) and `GarbagePanelBuffer` (the rows blocks reveal, rows a
    clearing block was already dealt first);
  - `StartClockReference`, `OutgoingGarbage` and `IncomingGarbage` for the garbage on its way on the cut frame: the
    sender's garbage queue (telegraph and transit) and the stack's own, copied as the game holds them with the game's
    clocks, and `StartClockReference` the stack's stopWatch on its next frame, which the puzzle counts as its first;
    `AttackPattern` for what an attack engine sends after it, out to `PuzzleCut.ATTACK_HORIZON`, and
    `GarbageDropColumns`. A game whose loader does not read these keys hides the whole set, so finishing such a draft is
    refused unless `--allowUnread`; take the keys out first, or put it in a set of its own.
  - The length of `GarbagePanelBuffer` decides when a clear puzzle is won. It is every block on the board by default, or
    one row when the only block is on its way, so one clear against it wins. Agree the win with the reviewer and trim
    the rows to it.
- `incoming` lists each block on its way: size, chain or not, `earned` and `arrives` (frames relative to the cut), the
  column it drops at, and `growing` for a chain not yet finished. A chain growing on an attack engine's telegraph grows
  and ends as it did in the game; one growing on another stack's telegraph ends on the puzzle's first frame, since what
  that stack does next depends on how it plays on.
- `warnings` says what the puzzle leaves out: panels not at rest (clearing panels come back, a clearing block is cut
  whole), pre-stop, a partly risen row, a chain another stack was growing. A board that was not at rest is better cut
  again at a frame where it was.

**Finishing a draft.**
1. Agree with the reviewer on what the puzzle asks, its Help Description and its set (a CPU category, or a new set with
   a description). Set the draft's `status` to `agreed` and `category` to the set name.
2. `panelAttackControl cpu/debugger/finish --draft=<file> --set=<name> --description=<help text>
   [--setDescription=<text>]` (`PuzzleQueue.finish(draftPath, setName, helpDescription[, file, setDescription])`)
   inserts the entry as text at the end of that set of `BuiltMissions.json` (or a new set at the end of the file),
   leaving the rest of the hand-formatted file as it was. It loads the result with the game's `PuzzleSet` loader before
   writing it, and removes the draft. It returns the puzzle's index in its set, the place in the file that the tree id
   `missions/cpu/<set>/<index>` uses. A puzzle with a key this game's loader does not read is refused, since that loader
   would hide the whole set; with `--allowUnread` (`allowUnread` argument) it is added and the keys are named in the
   warnings.
3. The reviewer opens `missions/cpu/<set>/<index>` in the debugger, plays it, and uses **Save my run as solution**,
   which calls `PuzzleQueue.saveSolution` (`setSolution(set, index, solution)` underneath; `panelAttackControl
   cpu/debugger/solution --set --index --solution` does the same from the terminal) to write `Solution` into that entry.
   The solution is played back first through `HeadlessMission.newSolutionPlayer`, as `cpu/missions` plays it, and
   refused unless it solves the puzzle.
4. The working copy has to pass every CPU mission: `panelAttackControl cpu/missions --cpu=StateBasedCPU
   --file=client/tests/StateBasedCPUMissions/BuiltMissions.json` has to show every one solved, then the full
   `cpu/missions` run. A new puzzle it fails is the failing situation for the next CPU fix.

## Left out

- Live CPU stepping (the CPU runs during recording only; playback never re-runs it).
- Editing a puzzle's board in the debugger (the game's puzzle editor exists for that).
- Rewinding client effects (pop particles, sounds) exactly; the stacks are exact.
