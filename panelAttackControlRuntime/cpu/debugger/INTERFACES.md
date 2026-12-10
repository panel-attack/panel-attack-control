# CPU debugger interfaces

The contract between the modules of [DESIGN.md](DESIGN.md). Every module below exists as a stub with these signatures; a lane fills in its own files and changes nothing here without telling the other lanes. Module paths are `tools.panelAttackControlRuntime.cpu.debugger.<File>`; the game checkout is mounted at `/`, so game modules load by their own paths. All code follows the game's CONTRIBUTING.md rules (`class(init, parent)`, requires at the top, `logger`, annotations, 2-space indent, 140 columns).

## Lanes and the files they own

| Lane | Files |
|---|---|
| 1 Shell | `DebuggerScene.lua`, `TreeView.lua`, `Transport.lua`, `scripts/cpu/debugger.lua` |
| 2 Catalog | `catalog/Catalog.lua`, `catalog/Missions.lua`, `catalog/Challenge.lua`, `catalog/Versus.lua`, `catalog/Solo.lua`, `catalog/OnlineReplays.lua` |
| 3 Recording and playback | `Track.lua`, `Timeline.lua`, `Recorder.lua`, `PlayerRecorder.lua` |
| 4 CPU | `Champion.lua`, `PlanCapture.lua`, `PlanOverlay.lua`, the alternatives hook in the game's `StateBasedCPU/StateBasedCPU.lua` |
| 5 Puzzles | `PuzzleCut.lua`, `PuzzleQueue.lua` |

Tests go in `panelAttackControlRuntime/tests/Debugger<Module>Tests.lua`, one file per module, owned by the module's lane. Adding them to `scripts/selfTest.lua` is left to whoever merges the lanes, since that file has other uncommitted work in it.

## Data shapes

```lua
---@alias DebuggerParticipant "player"|"champion"|"working"|"recorded"
-- player: a person, played live in the debugger. champion: the league's sealed champion (Champion.lua).
-- working: the checkout's folder the debugger's --cpu names. recorded: a seat of an online replay, whoever played it.

---@alias DebuggerItemKind "puzzle"|"challenge"|"versus"|"solo"|"replay"

---@class TreeNode
---@field id string path from the root, segments joined by "/", e.g. "missions/cpu/bridge/1"; unique and stable across runs
---@field label string what the tree shows
---@field children (fun(): TreeNode[])? called the first time the node is expanded; nil for a leaf
---@field item DebuggerItem? what a leaf opens
---@field badge string? shown after the label, e.g. "Y+ C- W+" (solved/lost per track); set through Catalog.setBadge

---@class TrackSpec
---@field name string column header, e.g. "You", "Modem-36", "Working copy", "Working copy vs Modem-36"
---@field seats DebuggerParticipant[] one per stack of the match, in seat order

---@class DebuggerItem
---@field kind DebuggerItemKind
---@field id string the TreeNode id of its leaf
---@field title string
---@field tracks TrackSpec[] puzzle/solo: three one-seat tracks (player, champion, working); versus: one two-seat track; replay: one track of "recorded" seats
---@field buildMatch (fun(spec: TrackSpec): MatchSetup)? builds a fresh, unstarted match for one track; nil for a replay
---@field replayPath string? absolute path of the replay file, for kind "replay"
---@field puzzle Puzzle? the puzzle a puzzle item plays, read by a cut for its type, timing and moves
---@field source ItemSource what PuzzleCut and PuzzleQueue need to say where a cut came from

---@class MatchSetup
---@field match Match engine match, not started; its stacks in seat order
---@field puzzle Puzzle? the puzzle being played, for puzzle items
---@field seed integer? the panel seed, for generated games
---@field level integer level the stacks play at (10 unless the item says otherwise)

---@class ItemSource
---@field kind DebuggerItemKind
---@field puzzleFile string? puzzle file the puzzle was loaded from
---@field setPath string[]? names of the nested puzzle sets down to the puzzle's set
---@field puzzleIndex integer?
---@field seed integer?
---@field difficulty integer? challenge mode
---@field stage integer? challenge mode
---@field mode string? solo: "vsSelf"|"timeAttack"|"training"; versus: "keepTest"|"series"
---@field series string? league results file, for a series game
---@field gameIndex integer? index into that file's games
---@field replayPath string?

---@alias TrackStatus "waiting"|"recording"|"live"|"ready"|"failed"
-- live: the player is playing it; failed: recording raised an error, Track.failure says what

---@class TrackResult
---@field outcome "solved"|"lost"|"won"|"draw"|"timeout"
---@field frame integer the frame the result was decided on
---@field winnerSeat integer? for two-seat tracks

---@class PlanSwap
---@field row integer engine row, 1 at the bottom
---@field col integer the swap's left column

---@class PlanAlternative
---@field name string the finder that produced it
---@field moves integer
---@field garbage integer garbage it sends, in panels
---@field chain integer chain length, 0 for none
---@field combo integer largest combo, 0 for none
---@field picked boolean
---@field reason string? why it won or lost the ranking
---@field cut string? set on a plan a rule took off the offer before the ranking: the rule's reason. Cut plans follow the ranked ones
---@field lasts integer? frames from its decision's start the plan leaves the stack at the least, its presses and the time in hand after them; nil where the health is not counting
---@field diesOn integer? the frame that time runs out on, the frame its health starts to drain
---@field diesPressing boolean? the stack tops out before the plan's last press; `diesOn` is that frame

---@class PlanFrame
---@field frame integer the stack clock this plan was read on
---@field seat integer
---@field decided boolean true on the frame a new decision was made, false when the plan is carried over
---@field route {swaps: PlanSwap[], cursorPath: PlanSwap[]} swaps in press order; cursor positions in walk order
---@field expectedBoard string? Board.snapshot string of the board the plan claims it leads to, never a pooled board
---@field alternatives PlanAlternative[] ranked best first, empty when nothing was ranked this frame
---@field mode string the mode the state-based CPU's last decision ranked its plans in
---@field modeWhy string? what on the board put it in that mode, and the frame the live board was read on
---@field coming {width: integer, height: integer, col: integer, frames: integer, growing: boolean}? the block on its way
---@field stopTime integer frames of stop time
---@field framesInHand integer? Priority.framesInHand at the decision
---@field live boolean? decided frames: whether the plan was made on the live board, false past the queue

---@class Keyframe
---@field frame integer
---@field state table opaque; made by Recorder.capture, read only by Recorder.restore

---@class Recording
---@field replay table the match's replay (ReplayV3 shape), inputs for every seat
---@field keyframes Keyframe[] ascending by frame, one every Recorder.KEYFRAME_INTERVAL frames
---@field plans table<integer, PlanFrame[]> per seat, ascending by frame, decided frames plus mode/coming changes
---@field frames integer frames recorded so far
---@field result TrackResult? set when the match ended
---@field failure string? set when recording raised an error
```

### PuzzleDraft (a file in `useCases/queue/`)

Named `<yyyymmdd-hhmmss>-<source>.json`, e.g. `20261003-141502-challenge-d6-s3.json`. `puzzle` uses the keys of a Version 3 puzzle file so it can be pasted into a set of `BuiltMissions.json`; `incoming` carries what the format has no keys for.

```json
{
  "Version": 1,
  "createdAt": "2026-10-03T14:15:02",
  "note": "typed in the debugger",
  "status": "draft",
  "category": null,
  "source": {"kind": "challenge", "itemId": "challenge/6/3/3", "title": "Difficulty 6 stage 3", "frame": 1234,
             "track": "working", "seat": 1, "seed": 20260927, "difficulty": 6, "stage": 3},
  "puzzle": {"Puzzle Type": "clear", "StartTiming": "First Input", "Moves": 0, "Stop": 40, "Shake": 0,
             "Stack": "...", "Panel Buffer": "rising rows", "Garbage Panel Buffer": "revealed rows",
             "CursorStartLeft": {"Column": 3, "Row": 6}},
  "incoming": [{"width": 6, "height": 2, "col": 1, "frames": 90, "isChain": true}]
}
```

`status` moves draft -> agreed (category set) -> added (in a BuiltMissions set) -> solved (the reviewer's run saved as its Solution).

## Modules

### DebuggerScene (lane 1)

```lua
---@class DebuggerScene : Scene
---@field name "DebuggerScene"
---@field tree TreeView
---@field transport Transport
---@field timeline Timeline?
---@field item DebuggerItem? the open item
---@overload fun(options: DebuggerSceneOptions): DebuggerScene
---@class DebuggerSceneOptions
---@field open string? a TreeNode id to open once the scene is shown

function DebuggerScene:openItem(item) end            -- builds its tracks (Recorder per CPU track, PlayerRecorder for "player") and a Timeline
function DebuggerScene:openPath(id) end              -- expands the tree down to id and opens its item; returns false if not found
function DebuggerScene:closeItem() end
function DebuggerScene:rerunWorkingCopy() end        -- Champion.reloadWorkingCopy(self.workingCpu), then records the working tracks again
function DebuggerScene:cutPuzzle(note) end           -- PuzzleCut.cut + PuzzleQueue.writeDraft on the paused frame of the selected track
function DebuggerScene:savePlayerSolution() end      -- PuzzleQueue.saveSolution from the player track
function DebuggerScene:leave() end                   -- pops the scene; scripts/cpu/debugger.lua ends when it is gone
```

The scene lays out and draws the tree, the stacks, the plan panel, the transport and the cut's note itself. Its one ui
element is `DebuggerSurface`, a canvas-sized element that hands it every touch; placing that element is the only code
that differs between checkouts with the layout solver (alpha) and the beta-based CPU branches. Keys come from the input
manager, the wheel and typed text from `love.wheelmoved` and `love.textinput`, which the scene takes while it is shown.

### TreeView (lane 1)

```lua
---@class TreeView
---@overload fun(options: TreeViewOptions): TreeView
---@class TreeViewOptions
---@field x number its rect, in canvas pixels
---@field y number
---@field width number
---@field height number
---@field roots TreeNode[]
---@field onOpen fun(node: TreeNode) called when a leaf is chosen

function TreeView:setRoots(roots) end
function TreeView:expand(id) end                     -- expands every ancestor and the node; returns the node or nil
function TreeView:select(id) end
function TreeView:refresh() end                      -- re-reads labels and badges
function TreeView:handleKey(key) end                 -- up/down/left/right/return; returns true if used
function TreeView:onTouch(x, y) end                  -- a touch inside its rect, in canvas pixels; onRelease on the same row activates it
function TreeView:draw() end
```

### Transport (lane 1)

```lua
---@class Transport
---@overload fun(options: TransportOptions): Transport
---@class TransportOptions
---@field x number its rect, in canvas pixels
---@field y number
---@field width number
---@field height number
---@field timeline Timeline?
---@field onRerun fun()
---@field onCut fun()
---@field onSaveSolution fun()

function Transport:setTimeline(timeline) end
function Transport:handleKey(key) end                -- space play/pause, left/right step, shift = 10 frames, [ ] speed, home/end; returns true if used
function Transport:onTouch(x, y) end                 -- the scrubber takes the touch and its drags; a button runs when the touch ends on it
function Transport:update() end                      -- names the play button for what it does now
function Transport:draw() end
```

### Catalog (lane 2)

```lua
Catalog.roots()                 --> TreeNode[]  Missions, Challenge mode, Vs battle, Vs self / Time attack / Training, Online replays
Catalog.find(id)                --> TreeNode?   walks children() down the id's segments
Catalog.setBadge(id, badge)                     -- kept for the session, read back by roots()/find()
Missions.node()                 --> TreeNode    "missions": Built In (game puzzle sets as nested), CPU (BuiltMissions.json sets)
Challenge.node()                --> TreeNode    "challenge": Difficulty 1-8 > Stage, on the league's seed
Versus.node()                   --> TreeNode    "versus": keep-test seeds (cpuRun.seed) and league series files > game
Solo.node()                     --> TreeNode    "solo": vsSelf / timeAttack / training > league seeds
OnlineReplays.node()            --> TreeNode    "replays": show matches and lobby sets, by pairing > date > file
```

### Track (lane 3)

```lua
---@class Track
---@field spec TrackSpec
---@field participant DebuggerParticipant spec.seats[1], the track's own participant
---@field status TrackStatus
---@field frameCount integer? final length once the recording is done
---@field recordedFrames integer frames recorded so far
---@field result TrackResult?
---@field failure string?
---@overload fun(spec: TrackSpec, source: Recorder|PlayerRecorder|string): Track  -- a recorder, or a replay file path

function Track:update(budgetSeconds) end             -- advances recording by a slice; no-op once ready
function Track:seek(frame) end                       -- playback match to frame: nearest keyframe at or before, then simulate; clamps to recordedFrames
function Track:planAt(frame, seat) end               --> PlanFrame?  the latest at or before frame
function Track:clientMatch() end                     --> ClientMatch? what the scene draws (PlayerStacks in seat order)
function Track:stacks() end                          --> Stack[] engine stacks at the current playback frame
```

### Timeline (lane 3)

```lua
---@class Timeline
---@field tracks Track[]
---@field frame integer
---@field speed number -8..16, negative plays backwards
---@field paused boolean
---@overload fun(tracks: Track[]): Timeline

function Timeline:play() end
function Timeline:pause() end
function Timeline:step(frames) end                   -- pauses, moves by frames (negative back)
function Timeline:seek(frame) end
function Timeline:setSpeed(speed) end
function Timeline:update(dt) end                     -- updates recording slices, advances frame when playing, seeks every track
function Timeline:lastFrame() end                    --> integer  furthest frame any track can show
```

### Recorder (lane 3)

```lua
Recorder.KEYFRAME_INTERVAL = 60
---@class Recorder
---@field spec TrackSpec
---@field setup MatchSetup
---@field recording Recording
---@overload fun(spec: TrackSpec, setup: MatchSetup, replayPath: string?, working: string?): Recorder  -- seats CPUs via Champion.cpuNameFor(participant, entry, working), PlanCapture.attach on each

function Recorder:step(budgetSeconds) end            --> boolean done  runs frames headless until the budget is spent or the match ends
function Recorder.capture(match) end                 --> table  engine state of every stack (not limited to the rollback ring)
function Recorder.restore(match, state) end          -- puts a captured state back into a playback match built from the same replay
```

### PlayerRecorder (lane 3)

```lua
---@class PlayerRecorder
---@field spec TrackSpec
---@field recording Recording plans stay empty
---@overload fun(spec: TrackSpec, setup: MatchSetup): PlayerRecorder

function PlayerRecorder:start() end                  -- the player's inputs drive seat 1 from the next update
function PlayerRecorder:update(dt) end               --> boolean done  one live frame, recorded with keyframes
function PlayerRecorder:solution() end               --> string?  the recorded inputs in puzzle Solution encoding
```

### Champion (lane 4)

```lua
Champion.current()              --> {entry: string, folder: string}?  e.g. {entry = "Modem-36", folder = "Modem36"} from league state.lua
Champion.seat()                 --> string folder  installs sealed/<entry>/cpu/<Name> as computerPlayers/<folder> if missing (untracked)
Champion.cpuNameFor(participant, entry?, working?) --> string?  working for "working" (an error when nil), the seated folder for champion, nil otherwise
Champion.reloadWorkingCopy(working)               -- drops common.engine.computerPlayers.<working>.* from package.loaded
```

### PlanCapture (lane 4)

```lua
PlanCapture.attach(cpu)                          -- turns tracing on and sets the alternatives hook below
PlanCapture.capture(cpu, stack, frame, seat)     --> PlanFrame?  nil when nothing changed since the last capture
```

The game-side hook is the CPU's observer: `attach` calls `StateBasedCpu:setObserver` with an observer whose `decided(observer, cpu, decision)` hears every decision that ranked plans (`decision.ranked`, `decision.pick`, `decision.passedOver`, `decision.reading`, `decision.time`), and replaces any other observer the CPU had. The listener copies what it needs; the answers and their boards are pooled. A CPU from before the observer takes the field `StateBasedCpu.alternativesListener` of type `fun(ranked: table[], picked: table?, context: table?, passedOver: table?)?` instead, called at the end of `chooseAndQueue`.

### PlanOverlay (lane 4)

```lua
PlanOverlay.drawRoute(plan, stack, x, y, scale)   -- numbered swap arrows and cursor path over a drawn stack
PlanOverlay.drawGhost(plan, x, y, scale)          -- plan.expectedBoard as a ghost board
PlanOverlay.drawPanel(plan, x, y, width, height)  -- alternatives table, mode, coming, stop time, frames in hand
```

### PuzzleCut (lane 5)

```lua
PuzzleCut.puzzleFrom(stack, match)  --> table puzzle, table[] incoming  the paused board as Version 3 puzzle keys
PuzzleCut.cut(item, track, frame, seat, note) --> PuzzleDraft
```

### PuzzleQueue (lane 5)

```lua
PuzzleQueue.QUEUE_DIR           -- "tools/panelAttackControlRuntime/cpu/useCases/queue", a LÖVE path: write through io at love.filesystem.getRealDirectory
PuzzleQueue.BUILT_MISSIONS      -- cpuRun.BUILT_MISSIONS, "client/tests/StateBasedCPUMissions/BuiltMissions.json" in the game checkout
PuzzleQueue.writeDraft(draft)              --> string path
PuzzleQueue.listDrafts()                   --> {path: string, draft: PuzzleDraft}[]
PuzzleQueue.appendToSet(puzzle, setName)   --> integer index  adds to that set of BuiltMissions.json, creating the set if needed
PuzzleQueue.saveSolution(source, solution) --> boolean  writes Solution into the BuiltMissions puzzle that source names
```

## Script

`panelAttackControl cpu/debugger --cpu=<folder> [--open=<tree id>] [--shot [--shotAfter=<frames>]]` pushes `DebuggerScene` with `{cpu = <folder>}`, the working copy's folder; the command refuses to start without `--cpu`. It waits until it is no longer on the navigation stack. `--open` opens a tree id once shown; `--shot` waits `--shotAfter` frames (60 by default), screenshots and leaves the scene, for automated checks.

## Change requests from catalog

- **`MatchSetup.maxFrames integer`** (added): the frame a recording stops at with outcome "timeout"/"draw", the same limit the measuring command uses: puzzle 4000, challenge 36000, keep test 7200, series 36000, vs self 7200, time attack 8000, training 18000 (`catalog/Setups.lua` `Setups.MAX_FRAMES`). Recorder should stop there.
- **Participant `"entry"` and `TrackSpec.entries string[]?`** (added): a league series game is played by two sealed entries that need not be the current champion or the working copy, e.g. Modem-35 vs Modem-36. Its track is `{name = "Modem-36 vs Modem-35", seats = {"entry", "entry"}, entries = {"Modem-36", "Modem-35"}}`, seats as played (`championSeat`). Lane 4: `Champion.cpuNameFor(participant, entry)` seats `sealed/<entry>/cpu/Modem` as `computerPlayers/<folder>` the way `seat()` does for the champion; lane 3: Recorder passes `spec.entries[seat]`.
- **`Catalog.reload()`** (added): drops every node read so far, so the next `roots()`/`find()` reads the puzzle files, league results and replays again (after `PuzzleQueue.appendToSet`, say). Badges are kept. `roots()` returns the same node tables until then, and each node's `children()` is read once and cached, so `TreeView` can hold the nodes.
- Stacks in `setup.match.stacks` are in seat order; extra stacks after the seats are SimulatedStacks (challenge stage's challenger, training's attacker, a puzzle's attack pattern). A stack is created with `is_local = true` for a `"player"` seat and for every puzzle stack (as HeadlessMission does), false otherwise.
- Ids: `missions/builtin/<set path, "puzzle_set_name_" dropped>/<file index>`, `missions/cpu/<set>/<file index>`, `challenge/<difficulty>/<stage>/<game number>`, `versus/keep/<first>-<last>/<n>`, `versus/series/<champion>-vs-<contender>/<game number>`, `solo/<vsSelf|timeAttack|training>/<n>`, `replays/<show|lobby>/<pairing>/<YYYY-MM-DD>/<file name without .json>`. A puzzle's index is its entry in the file (`Puzzle.fileIndex`), which is also `source.puzzleIndex`.

## Change requests from plans

- **`PlanCapture.capture(cpu, stack, frame, seat)` and `attach(cpu)` take the `ComputerPlayer` that `ComputerPlayer.load` returns or its `.implementation`**; both unwrap it. Call `capture` once per recorded frame, after `match:run()`, with `frame = stack.clock`: a swap pressed on the frame its plan was decided is read from `stack.confirmedInput[stack.clock]`.
- **Listener signature is `alternativesListener(ranked, picked, context)`** (third argument added): `context = {rankMode, live, inHand, readAt}`, so a PlanFrame gets the ranking mode for its reasons and `framesInHand` without the CPU's tracing on. `attach` does not turn `STATE_BASED_CPU_TRACE` tracing on. A sealed champion predates the hook, so its PlanFrames have routes, boards, mode and coming but empty `alternatives`.
- **`PlanSwap` gains `at integer`** (frames after `PlanFrame.frame` the swap goes out on, from the queue as it stood; 0 for one pressed on the decision frame) and **`held boolean?`** (the last swap of a clear held for the block on its way, pressed once the block is down, so its `at` is a lower bound). `route` gains **`raises integer`** (raise presses on the queue).
- **`PlanFrame` gains `queued {description: string, left: integer}[]`** (each queued plan's first line, e.g. `matches plan (r3 c1->4) off the live board read at frame 15`, and the frames it had left on the plan frame, waits included) and **`readAt integer?`** (decided frames: the frame the board was read on). `PlanAlternative` gains **`detail string`** (its moves as `(r3 c1->4)`). `stopTime` is `stop_time + pre_stop_time`.
- A new PlanFrame comes when a decision was made, the mode, block on its way or expected board changed, the queue is not the last one with its head pressed, the head was held, or the cursor is off the route (a row rose). Playback of frame f uses `Track:planAt(f)`; swaps with `at < f - plan.frame` are already pressed and `drawRoute` leaves them out by `stack.clock`.
- **`PlanOverlay.drawRoute(plan, stack, x, y, scale)`**: `stack` is the engine stack (`height`, `displacement`, `clock`), `x, y` the screen position of the stack frame's top left (`xOffset + frameOriginX * gfxScale`), `scale` its `gfxScale`. Added **`PlanOverlay.drawRouteOn(plan, playerStack, xOffset, yOffset)`** which reads those off a PlayerStack; call it after the stack's `render`. `drawGhost` draws a cell `8 * scale` pixels square with its top left at `x, y` (scale 1.5 gives a 12 px cell, 72 x 144+ for a 6 x 12 board). `drawPanel` scissors its text to the box; about 14 px per line. Helpers: `PlanCapture.snapshotOf(board)`, `PlanCapture.routeOf(stack, inputs, heldFrom)`, `PlanOverlay.rowsOf(snapshot)`, `PlanOverlay.linesOf(plan)`.
- Tests: `tests/DebuggerPlanCaptureTests.lua` (returns a one-line summary string). It is not in `scripts/selfTest.lua` yet, like the other lanes' tests.

## Change requests from cut

- **`Track:engineMatch()`** (optional, lane 3): the engine `Match` the playback is at, so a cut can read the garbage the other seats are sending (`match.garbageTargets`, each sender's `outgoingGarbage`). `PuzzleCut.cut` uses it when the track has it; without it only the stack's own incoming queue is read.
- **`PuzzleCut.puzzleFrom(stack, match?, sourcePuzzle?)` returns `puzzle, incoming, warnings`**: `sourcePuzzle` gives the type, start timing and swaps left of a puzzle being played. `cut` gets it from `item.buildMatch(track.spec).puzzle`, so `buildMatch` should not start the match or seat CPUs.
- **Draft keys**: the puzzle keys are `PanelBuffer` and `GarbagePanelBuffer`, with no spaces, as the game reads them; the example above was wrong. `AttackPattern` and `GarbageDropColumns` are the game's keys from `active/attackPatternPuzzles`. The draft also has `slug` (its file name), `readme`, `warnings` (what the puzzle leaves out), `source.clock` (the stack's clock) and `source.trackName`. Each `incoming` entry is `{width, height, isChain, isMetal, where = "staged"|"transit"|"waiting", earned, arrives?, links?, growing?, endsAt?, col}`, with times in frames relative to the cut.
- **PuzzleQueue**:
  - `writeDraft(draft, directory?)` and `listDrafts(directory?)` add `readDraft(path)`.
  - `appendToSet(puzzle, setName, file?, setDescription?) --> index?, problem?, warnings?`.
  - New `finish(draftPath, setName, helpDescription, file?, setDescription?) --> index?, problem?, warnings?`, which appends and removes the draft.
  - New `setSolution(setName, index, solution, file?) --> saved, problem?`.
  - `saveSolution(source, solution)` writes only into `BuiltMissions.json` (`source.puzzleFile == PuzzleQueue.BUILT_MISSIONS`), at `source.setPath[#source.setPath]` and `source.puzzleIndex` (the file index).
  - `file` is a path on disk.
  - Puzzles have no name. The format has no key for one, and the loader hides a set with a key it does not know, so a puzzle is its set plus its index in the file.
- **The scene calls `Catalog.reload()` after `finish`/`appendToSet`**, so the new puzzle shows under Missions > CPU.
- **A command for the agent's side** (not in lane 5's files): `scripts/cpu/debugger/finish.lua`, i.e. `panelAttackControl cpu/debugger/finish --draft=<path> --set=<name> --description=<text> [--setDescription=<text>]`, and `cpu/debugger/solution --set --index --solution`, which call `PuzzleQueue.finish` and `setSolution` (built at the merge; both take `--file=<path on disk>` for a scratch copy).
- Tests: `tests/DebuggerPuzzleCutTests.lua` and `tests/DebuggerPuzzleQueueTests.lua`. Neither is in `scripts/selfTest.lua` yet.

## Change requests from ui

- **`Transport:handleKey(key, shift?)`**: `shift` is optional and read from the input manager when nil, so tests can pass it. Added **`Transport:setStatus(text)`**, the one-line message beside the action buttons that the scene uses for every action's outcome (cut written, solution saved, failures).
- **`TreeView`** adds `setOpen(id)` (marks the open leaf), `setBadge(id, badge)` (sets the badge on the node it holds; the scene calls it together with `Catalog.setBadge`), `scroll(rows)`, `collapse(id)`, option `stateFile` (expansion and selection saved in the save directory, `debuggerTree.txt`; also kept in memory for the session) and `TreeView.forgetSession()` for tests. It holds the nodes `roots()` returns and reads each `children()` once until `setRoots` is called again.
- **`DebuggerSceneOptions`** adds `roots` and `treeStateFile` (false for none), for tests. `DebuggerSceneOptions.cpu` (required) names the working copy's folder. `DebuggerScene.buildTrack(item, spec, working) --> Track, recorder?` builds a track; tests replace `scene.buildTrack`. A build that raises leaves its slot showing the error and the other tracks playing.
- **Keys**: tab swaps which pane gets keys first (tree or transport; a click also moves it), f5 calls `Catalog.reload()` and resets the tree's roots, the mouse wheel scrolls the tree or steps a frame over the stage. While a track is `"live"` only escape reaches the scene, so the arrows and space drive the player's stack.
- **Drawing**: the scene draws each seat of `Track:clientMatch().stacks` itself (`gfxScale`, `moveToPosition`, `render(matchEnded, 0, 0)`, then `Telegraph:render` when the stack has a `garbageTarget`), skipping stacks with neither `player` nor `engine.healthEngine` as `ClientMatch:render` does. It loads a stack's character with `ModController:loadModFor(character, stack, true)` before the first draw and releases it when the item closes, so Track need not. `PlanOverlay.drawRoute(plan, stack.engine, frameX, frameY, gfxScale)` is called on every CPU seat while paused; `drawGhost(plan, x, y, 2)` and `drawPanel` fill the 300 px plan panel for the selected seat (the first CPU seat until a stack is clicked).
- **Optional `Track.expectedFrames integer?`** (lane 3): when set, a recording slot reads `recording 61%`; without it, `recording f1234`.

## Change requests from playback

- **`Recorder(spec, setup?, replayPath?, working?)`** and **`Recorder.forReplay(spec, path)`**: a replay file is indexed by a Recorder with no setup (Track does this for a string source). `Recording` gains **`inputs table<integer, string[]>`**, each stack's live `confirmedInput`, which Track copies into its playback as the recording grows. `MatchSetup.maxFrames` is honoured; without it a puzzle stops at `Recorder.PUZZLE_MAX_FRAMES` (4000) and anything else at `Recorder.MAX_FRAMES` (36000), and a replay at its duration + 60.
- **Recorder seats `"entry"` seats** with `Champion.cpuNameFor(participant, spec.entries[seat], working)`, and captures plans with `frame = stack.clock`, as asked by catalog and plans.
- **`Track:setSource(source)`** starts a track over on a new recorder (a re-run after a hot reload); **`Track:startLive()`** starts a PlayerRecorder source. Added fields **`Track.frame`** (the frame playback is on), **`Track.playback`**, **`Track.expectedFrames`** (a replay's duration, else the recorder's frame cap) and **`Track:engineMatch()`**, as asked by ui and cut.
- **`PlayerRecorder:isLive()`**, **`PlayerRecorder:stop()`** (ends the run as "timeout"; the scene calls it on escape) and a replaceable **`PlayerRecorder.readInput`** (the keyboard and pads by default; tests feed a solution). A PlayerRecorder runs one frame per `update`, so the scene calls `Timeline:update` once per game frame while a track is live; `Timeline` follows the live track's frame and does not take transport keys then.
- **Champion** (listed under lane 4, built here as tasked) adds `Champion.seatEntry(entry, leagueRoot?, checkoutRoot?) --> folder, changed`, `Champion.current(leagueRoot?)` and `Champion.unload(folder)`. A seat whose files already match the sealed entry is not written again.
- **Playback after a game over is the client's**: once a stack has died, its PlayerStack marks the panels dead the way the game shows a lost stack, so the playback's engine state from that frame on differs from a bare engine run. Seeking matches a straight re-simulation on every frame up to the game over.


## Resolved at the merge

- Every lane's tests are in `scripts/selfTest.lua` (`panelAttackControl run selfTest --filter=Debugger`).
- `scripts/cpu/debugger/finish.lua` and `scripts/cpu/debugger/solution.lua` exist; the puzzle text flag is `--description` (`--help` is the CLI's own).
- `PlayerRecorder` starts its match and takes keyframe 0 when built (`prepare`), so the player's slot shows the board before they click it; `start()` only hands them the stack.
- Escape while the player plays stops their run (`DebuggerScene:stopPlaying`); a second escape leaves the debugger.
- `Timeline:isGrowing` ignores the player's track while it waits for them, so playback still stops at the end of the CPU tracks.
- `Track:playersFor` gives a challenger a character (`setCharacterForStage`), which `ClientStack` asserts; challenge stages play back.
- Replay tracks carry the two player names as `TrackSpec.entries`, so seats and results read the players instead of "Recorded".
- `PlanOverlay.drawPanel` wraps long lines to the box.
- Missions > CPU lists a set of `BuiltMissions.json` that the game's loader hid as a leaf without an item, `<set>  (hidden: unread key)`; on this branch that is `firstBlock` and `toppedOut`, which need `AttackPattern`/`GarbageDropColumns` from `active/attackPatternPuzzles`.
