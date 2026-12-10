-- The CPU folder under common/engine/computerPlayers that plays the missions and stages cut here.
local CPU = "StateBasedCPU"
local PuzzleCut = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleCut")
local PuzzleQueue = require("tools.panelAttackControlRuntime.cpu.debugger.PuzzleQueue")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local ChallengeMode = require("client.src.ChallengeMode")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local PuzzleSet = require("client.src.PuzzleSet")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

local SCRATCH = "debuggerPuzzleCutTests"
local MISSION = "revealedRowDown#1"
local CUT_FRAME = 40
-- the CPU clears revealedRowDown#1's blocks well before this clock
local CLEARED_BY = 900

local IDLE_PLAYER = {
  run = function(_, stack)
    stack:receiveConfirmedInput(KeyDataEncoding.idle)
  end
}

---@return table mission
local function builtMission(name)
  for _, mission in ipairs(cpuRun.loadMissionsToPlay({getArg = function(_, key) return key == "file" and cpuRun.BUILT_MISSIONS or nil end,
                                               fail = function(_, reason) error(reason) end})) do
    if mission.name == name then
      return mission
    end
  end
  error("no built mission " .. name)
end

-- A track as the debugger's Track offers itself to a cut: the CPU plays the mission headless, seek runs it forward
---@param mission table
---@return table track
local function missionTrack(mission)
  local match = Match(mission.puzzle:toPanelSource(false), mission.puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  stack:setMaxRunsPerFrame(1)
  match:start()
  local player = HeadlessMission.loadPlayer(CPU, match, stack)
  player.strict = false
  match.computerPlayers[1] = player

  return {
    spec = {name = "Working copy", seats = {"working"}},
    participant = "working",
    seek = function(_, frame)
      while stack.clock < frame and not match:hasEnded() do
        match:run()
      end
    end,
    getStacks = function()
      return {stack}
    end,
    getEngineMatch = function()
      return match
    end,
  }
end

---@param mission table
---@return table item
local function missionItem(mission)
  return {
    kind = "puzzle",
    id = "missions/cpu/" .. mission.set .. "/" .. mission.index,
    title = mission.name,
    tracks = {{name = "Working copy", seats = {"working"}}},
    buildMatch = function()
      return {match = nil, puzzle = mission.puzzle, level = 10}
    end,
    source = {kind = "puzzle", puzzleFile = cpuRun.BUILT_MISSIONS, setPath = {mission.set}, puzzleIndex = mission.index},
  }
end

-- The stack a puzzle starts with
---@param puzzle table
---@return table stack
local function startedStack(puzzle)
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  match:start()

  return stack
end

---@return string directory on disk
local function scratchDirectory()
  love.filesystem.createDirectory(SCRATCH)
  return love.filesystem.getSaveDirectory() .. "/" .. SCRATCH
end

local function testACutPuzzleStartsOnTheBoardItWasCutFrom()
  local mission = builtMission(MISSION)
  local track = missionTrack(mission)
  local draft = PuzzleCut.cut(missionItem(mission), track, CUT_FRAME, 1, "test cut")
  local stack = track:getStacks()[1]
  local cutBoard = table.concat(PuzzleCut.toStackRows(stack), "/")
  local cutRow0 = PuzzleCut.getRisingRows(stack, 0)

  local path = assert(PuzzleQueue.writeDraft(draft, scratchDirectory()), "the draft was not written")
  local readBack = assert(PuzzleQueue.readDraft(path), "the draft does not read back")
  os.remove(path)
  local puzzle = assert(PuzzleSet.readPuzzle(readBack.puzzle, "cut", 1, 3), "the draft's puzzle does not load")
  local started = startedStack(puzzle)

  assert(stack.clock == CUT_FRAME, "cut at clock " .. stack.clock)
  local board = table.concat(PuzzleCut.toStackRows(started), "/")
  assert(board == cutBoard, "the puzzle starts on " .. board .. ", the game was on " .. cutBoard)
  assert(PuzzleCut.getRisingRows(started, 0) == cutRow0, "row 0 is " .. PuzzleCut.getRisingRows(started, 0) .. ", was " .. cutRow0)
  assert(started.cur_row == stack.cur_row and started.cur_col == stack.cur_col, "the cursor moved")
  assert(started.stop_time == stack.stop_time and started.shake_time == stack.shake_time, "stop or shake changed")
end

-- The colours of the rows clearing blocks are turning into, bottom row first, "" where none is
---@param stack table
---@return string
local function convertingColours(stack)
  local text = {}
  for row = 1, #stack.panels do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage and panel.state == "matched" and panel.y_offset == -1 then
        text[#text + 1] = row .. "," .. col .. "=" .. panel.color
      end
    end
  end
  return table.concat(text, " ")
end

-- the board is cut with its clearing blocks whole, so the puzzle clears them again and has to deal the same rows
-- The first clock the CPU's game has a block clearing on, read off a run of its own since the CPU's play decides it
---@param mission table
---@return integer?
local function firstClearingFrame(mission)
  local track = missionTrack(mission)
  local stack = track:getStacks()[1]
  while convertingColours(stack) == "" and stack.clock < CLEARED_BY and not track:getEngineMatch():hasEnded() do
    track:seek(stack.clock + 1)
  end
  return convertingColours(stack) ~= "" and stack.clock or nil
end

local function testAPuzzleCutMidClearRevealsWhatTheGameRevealed()
  local mission = builtMission(MISSION)
  local clearing = assert(firstClearingFrame(mission), "nothing was clearing by clock " .. CLEARED_BY)
  local track = missionTrack(mission)
  local draft = PuzzleCut.cut(missionItem(mission), track, clearing, 1, "")
  local game = convertingColours(track:getStacks()[1])
  local puzzle = assert(PuzzleSet.readPuzzle(draft.puzzle, "cut", 1, 3), "the draft's puzzle does not load")
  local match = Match(puzzle:toPanelSource(false), puzzle:toGameMode().matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
  stack:setMaxRunsPerFrame(1)
  match:start()
  match.computerPlayers[1] = IDLE_PLAYER
  while convertingColours(stack) == "" and stack.clock < 10 do
    match:run()
  end

  assert(game ~= "", "nothing was clearing at clock " .. clearing)
  assert(convertingColours(stack) == game, "the puzzle revealed " .. convertingColours(stack) .. ", the game " .. game)
end

local function testACutSaysWhereItCameFrom()
  local mission = builtMission(MISSION)
  local draft = PuzzleCut.cut(missionItem(mission), missionTrack(mission), CUT_FRAME, 1, "a note")

  assert(draft.source.itemId == "missions/cpu/revealedRowDown/1", tostring(draft.source.itemId))
  assert(draft.source.frame == CUT_FRAME and draft.source.seat == 1 and draft.source.track == "working")
  assert(draft.source.puzzleFile == cpuRun.BUILT_MISSIONS and draft.source.setPath[1] == "revealedRowDown")
  assert(draft.note == "a note" and draft.status == "draft" and draft.slug == "missions-cpu-revealedrowdown-1", draft.slug)
end

-- the board has started running, so the puzzle cannot wait for a first press the way the mission did
local function testABoardCutWhileRunningStartsImmediately()
  local mission = builtMission(MISSION)
  local draft = PuzzleCut.cut(missionItem(mission), missionTrack(mission), CUT_FRAME, 1, "")

  assert(draft.puzzle.StartTiming == "Immediately", draft.puzzle.StartTiming)
end

-- Each block that reaches the stack's garbage queue from now on, as "frame width x height", the frame counted on the stack's stop watch
-- from its first one here; the stack stands still, so the board cannot change what is sent
---@param match table
---@param stack table
---@param frames integer
---@return string[]
local function arrivalsWhileStandingStill(match, stack, frames)
  local arrivals = {}
  local start = stack.stopWatch
  local seen = #stack.incomingGarbage.history
  while stack.stopWatch < start + frames and not match:hasEnded() do
    stack:receiveConfirmedInput(KeyDataEncoding.idle)
    match:run()
    local history = stack.incomingGarbage.history
    for i = seen + 1, #history do
      arrivals[#arrivals + 1] = string.format("%d %dx%d", stack.stopWatch - start, history[i].width, history[i].height)
    end
    seen = #history
  end

  return arrivals
end

---@param arrivals string[]
---@return string
local function listed(arrivals)
  return #arrivals == 0 and "nothing" or table.concat(arrivals, ", ")
end

-- A challenge stage played by the CPU until a chain is growing on the challenger's telegraph with other blocks on their way
---@return table match
---@return table stack
local function challengeWithAChainGrowing()
  local stage = ChallengeMode.createStages(ChallengeMode, 6)[3]
  local match = Match(GeneratorSource(cpuRun.getSeed(1), true), GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE).matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
  stack:setMaxRunsPerFrame(1)
  local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
  match:addTarget(challenger, stack)
  match:addTarget(stack, challenger)
  match:start()
  local player = ComputerPlayer.load(CPU, stack, match)
  player.strict = false
  match.computerPlayers[1] = player

  local function chainGrowing()
    local current = challenger.outgoingGarbage.currentChain
    return current and current.height >= 2 and #PuzzleCut.listIncoming(stack, match) >= 2
  end
  while not chainGrowing() and stack.clock < 6000 and not match:hasEnded() do
    match:run()
  end
  assert(chainGrowing(), "no chain was growing on the challenger's telegraph by clock " .. stack.clock)
  match.computerPlayers[1] = nil

  return match, stack
end

-- the puzzle starts with the blocks on their way as they were at the cut, and the challenger's attacks after it, so standing still
-- in the puzzle, every block reaches the garbage queue on the frame it did in the game
local function testAPuzzleCutFromAChallengeSendsWhatTheGameSent()
  local match, stack = challengeWithAChainGrowing()
  local puzzleKeys = PuzzleCut.buildPuzzle(stack, match)
  local puzzle = assert(PuzzleSet.readPuzzle(puzzleKeys, "cut", 1, 3), "the cut is not a puzzle the game loads")
  local valid, problems = puzzle:validate()
  assert(valid, problems)

  local inGame = arrivalsWhileStandingStill(match, stack, 900)

  local puzzleMatch = Match(puzzle:toPanelSource(), puzzle:toGameMode().matchRules)
  local puzzleStack = puzzleMatch:createStackWithSettings(LevelPresets.getModern(10), false, "controller")
  puzzleStack:setMaxRunsPerFrame(1)
  cpuRun.seatAttacker(puzzleMatch, puzzleStack, puzzle)
  puzzleMatch:start()
  local inPuzzle = arrivalsWhileStandingStill(puzzleMatch, puzzleStack, 900)

  assert(#inGame > 0, "nothing reached the garbage queue in the game")
  assert(listed(inPuzzle) == listed(inGame), "in the game: " .. listed(inGame) .. "\nin the puzzle: " .. listed(inPuzzle))
end

-- the cut reads the puzzle the item carries instead of building another match for it
local function testACutReadsThePuzzleFromTheItem()
  local mission = builtMission(MISSION)
  local item = missionItem(mission)
  item.puzzle = {puzzleType = "moves", moves = 50, startTiming = 1}
  local built = 0
  item.buildMatch = function()
    built = built + 1
    return {puzzle = mission.puzzle}
  end

  local draft = PuzzleCut.cut(item, missionTrack(mission), CUT_FRAME, 1, "")

  assert(built == 0, "the cut built " .. built .. " matches")
  assert(draft.puzzle["Puzzle Type"] == "moves", draft.puzzle["Puzzle Type"])
end

-- 0 moves means no limit in a puzzle file, so a moves puzzle cut with none left keeps its own count and says so
local function testAMovesPuzzleCutWithNoSwapsLeftKeepsItsMoves()
  local stack = startedStack(builtMission(MISSION).puzzle)
  stack.swapCount = 3

  local puzzle, _, warnings = PuzzleCut.buildPuzzle(stack, nil, {puzzleType = "moves", moves = 3, startTiming = 1})

  assert(puzzle.Moves == 3, "Moves is " .. tostring(puzzle.Moves))
  assert(string.find(table.concat(warnings, "\n"), "no limit", 1, true), table.concat(warnings, "\n"))
  stack.swapCount = 1
  puzzle = PuzzleCut.buildPuzzle(stack, nil, {puzzleType = "moves", moves = 3, startTiming = 1})
  assert(puzzle.Moves == 2, "Moves is " .. tostring(puzzle.Moves))
end

testACutPuzzleStartsOnTheBoardItWasCutFrom()
testACutReadsThePuzzleFromTheItem()
testAMovesPuzzleCutWithNoSwapsLeftKeepsItsMoves()
testAPuzzleCutMidClearRevealsWhatTheGameRevealed()
testACutSaysWhereItCameFrom()
testABoardCutWhileRunningStartsImmediately()
testAPuzzleCutFromAChallengeSendsWhatTheGameSent()
