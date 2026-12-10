-- Runs the game's own mission puzzles headlessly, so a CPU can be measured against what a person
-- solving a puzzle actually has to do rather than against another CPU. Self play only ever tells
-- you which of two bots is less bad; the mission set is the boards a human designed to teach one
-- technique each, and every one of them ships with the input string somebody solved it with.
--
-- The recorded solutions are what makes the numbers here worth anything: replaying them has to
-- solve the puzzles they were recorded for, and a runner that cannot reproduce them is measuring
-- something other than the game.
require("client.src.globals")
require("client.src.localization")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local InputCompression = require("common.data.InputCompression")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local PuzzleSet = require("client.src.PuzzleSet")

---@class MissionPuzzle
---@field set string the name of the innermost puzzle set the puzzle sits in
---@field tier string the name of the mission group that set belongs to: beginner, novice and so on
---@field index integer the puzzle's position within its set
---@field name string set and position, which is how a puzzle is referred to in a report
---@field puzzle Puzzle
---@field level integer? the level the mission is played at, as its set's name asks (" at level 8"); the level the
---puzzles were recorded at when not given

---@class PuzzleAttempt
---@field solved boolean
---@field frames integer how many frames the stack ran for
---@field reason string "solved", "failed" when the puzzle ended in defeat, "crashed" when the CPU threw, "timeout" when
---it never ended
---@field failure string? what the CPU threw, where it did
---@field garbageLeft integer garbage panels still on the board, which is what a clear puzzle is asking for
---@field panelsLeft integer matchable panels still on the board, which is what the other two ask for
---@field rowsRevealed integer rows of the garbage buffer revealed, which is how far a clear puzzle got

---@class HeadlessMission
local HeadlessMission = {}

HeadlessMission.PUZZLE_FILE = "client/assets/default_data/puzzles/Puzzles.json"
HeadlessMission.MISSION_SET = "puzzle_set_name_mission"

-- The puzzles were recorded at level 10 and the game itself forces level 10 whenever it plays a
-- solution back, so anything else measures a different game to the one the solutions were made in.
local PUZZLE_LEVEL = 10
-- Well past the longest recorded solution, which leaves room for a CPU that walks its cursor further
-- than a person would without letting one that has stopped playing sit there forever.
local DEFAULT_MAX_FRAMES = 3600

---@type PuzzleSet?
local missionSet = nil

-- Reads the puzzle sets of a puzzle file. Reading is deferred rather than done when this file is
-- required because it needs the localization table, which the standalone entry point only has
-- after it has mounted the repository.
---@param file string a path the game's filesystem can read
---@return PuzzleSet[]
local function loadPuzzleSets(file)
  -- Localization.init is the loader until it has run and the flag true afterwards, so asking
  -- whether it is still callable is the same question as asking whether the table is loaded.
  if type(Localization.init) == "function" then
    Localization:init()
  end

  return PuzzleSet.loadFromFile(file) or {}
end

-- Finds the mission set in the game's own puzzle file.
---@return PuzzleSet
local function loadMissionSet()
  for _, set in ipairs(loadPuzzleSets(HeadlessMission.PUZZLE_FILE)) do
    if set.setName == HeadlessMission.MISSION_SET then
      return set
    end
  end

  error("no puzzle set named " .. HeadlessMission.MISSION_SET .. " in " .. HeadlessMission.PUZZLE_FILE)
end

---The level a set's name asks its missions to be played at, " at level 8" at its end; nil for the usual level.
---@param setName string
---@return integer?
local function getLevelAskedBy(setName)
  return tonumber(string.match(setName, " at level (%d+)$"))
end

-- Flattens the mission tree into the puzzles it holds, keeping the name of the set each came from.
-- The set names are the whole point of the mission set: they say which technique the puzzle is
-- teaching, so a failure list of set names is a list of the things a CPU cannot do.
---@param set PuzzleSet
---@param tier string
---@param missions MissionPuzzle[]
local function collect(set, tier, missions)
  for index, puzzle in ipairs(set.puzzles) do
    missions[#missions + 1] = {set = set.setName, tier = tier, index = index,
                               name = set.setName .. "#" .. index, puzzle = puzzle, level = getLevelAskedBy(set.setName)}
  end

  for _, subset in ipairs(set.puzzleSets) do
    collect(subset, tier == "" and subset.setName or tier, missions)
  end
end

---Every puzzle of the game's mission set, in the order the game presents them.
---@return MissionPuzzle[]
function HeadlessMission.loadGameMissions()
  missionSet = missionSet or loadMissionSet()
  local missions = {}
  collect(missionSet, "", missions)

  return missions
end

---Every puzzle of every set in a puzzle file, with each set of the file as a tier the way each set of the mission set
---is one.
---@param file string a path the game's filesystem can read
---@return MissionPuzzle[]
function HeadlessMission.loadMissionsFromFile(file)
  local missions = {}
  for _, set in ipairs(loadPuzzleSets(file)) do
    collect(set, set.setName, missions)
  end

  return missions
end

---How many rows of the puzzle's garbage buffer the stack revealed: a clear puzzle is won on the
---last of them, and a failure is measured by how many it got through.
---@param stack table
---@param puzzle Puzzle
---@return integer rows
local function countRowsRevealed(stack, puzzle)
  local given = 0
  if puzzle.garbageBuffer then
    given = #puzzle.garbageBuffer
  end
  local left = #stack.panelSource.garbagePanelBuffer

  return math.ceil((given - math.min(given, left)) / stack.width)
end

---What the board still had on it when the puzzle ended. A failure that leaves a full board of
---garbage was not planned at all; one that leaves a single block ran out of time or panels, and the
---two want opposite fixes.
---@param stack table
---@return integer garbage
---@return integer panels
function HeadlessMission.countGarbageAndPanelsLeft(stack)
  local garbage, panels = 0, 0
  for row = 1, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage then
        garbage = garbage + 1
      elseif panel.color ~= 0 and panel.color ~= 9 then
        panels = panels + 1
      end
    end
  end

  return garbage, panels
end

---@class PuzzleAttemptOptions
---@field level integer? the level to play it at, the level the puzzles were recorded at when not given

---Plays one puzzle, building its driver once the match exists.
---@param puzzle Puzzle
---@param makeDriver fun(match: table, stack: table): table builds the computer player, once the match it plays exists
---@param maxFrames integer?
---@param options PuzzleAttemptOptions?
---@return PuzzleAttempt
function HeadlessMission.attempt(puzzle, makeDriver, maxFrames, options)
  options = options or {}
  local mode = puzzle:toGameMode()
  local match = Match(puzzle:toPanelSource(false), mode.matchRules)
  local stack = match:createStackWithSettings(LevelPresets.getModern(options.level or PUZZLE_LEVEL), true, "controller")
  stack:setMaxRunsPerFrame(1)
  match:start()

  -- Built here rather than by the caller because a CPU needs the match it is playing, and the
  -- match does not exist until this point. Registered with the match rather than pumped by this
  -- loop, so a puzzle is played the way the game plays one: Match:run asks the computer player for
  -- the frame's input and queues it on the stack.
  match.computerPlayers[1] = makeDriver(match, stack)

  for _ = 1, maxFrames or DEFAULT_MAX_FRAMES do
    match:run()
    if match:hasEnded() then
      -- a puzzle stack that never went game over ended by fulfilling its win condition, which is
      -- the same test the puzzle scene applies when it decides whether to advance to the next one
      local solved = not match.aborted and stack.game_over_clock <= 0
      local garbage, panels = HeadlessMission.countGarbageAndPanelsLeft(stack)
      local reason = "solved"
      if not solved then
        reason = "failed"
      end

      return {solved = solved, frames = stack.clock, reason = reason, garbageLeft = garbage, panelsLeft = panels,
              rowsRevealed = countRowsRevealed(stack, puzzle)}
    end
  end

  local garbage, panels = HeadlessMission.countGarbageAndPanelsLeft(stack)

  return {solved = false, frames = stack.clock, reason = "timeout", garbageLeft = garbage,
          panelsLeft = panels, rowsRevealed = countRowsRevealed(stack, puzzle)}
end

---Presses back the input string a person solved this puzzle with.
---
---A computer player like any other, so that the recorded solutions and the CPUs being measured
---go through one path: a runner that cannot reproduce the solutions is measuring something other
---than the game, and that check is worth nothing if the two are played differently. Not held to the
---frame limit, because reading a character off a string is not a decision and the limit is about
---decisions.
---@param puzzle Puzzle
---@param stack table
---@return table computerPlayer
function HeadlessMission.newSolutionPlayer(puzzle, stack)
  local inputs = InputCompression.decompressInputString2(puzzle.solution or "")
  local frame = 0

  local implementation = {
    name = "recorded solution",
    getInput = function()
      frame = frame + 1
      local input = string.sub(inputs, frame, frame)

      return input ~= "" and input or KeyDataEncoding.idle
    end,
    setConfig = function() end,
    getConfigs = function()
      return {Solution = {}}
    end,
  }

  local player = ComputerPlayer(implementation.name, "Solution", stack, implementation)
  player.strict = false

  return player
end

---Builds a named computer player for one puzzle, held to the game's own limits.
---
---The game's ComputerPlayer applies the input and thinking allowances, so a CPU measured here is
---held to exactly what a client holds it to.
---@param name string a folder under common/engine/computerPlayers
---@param match Match the match being played
---@param stack table the stack it will play
---@return table computerPlayer
function HeadlessMission.loadPlayer(name, match, stack)
  local player = ComputerPlayer.load(name, stack, match)
  HeadlessMission.lastThinkBudget = player.thinkBudget

  return player
end

---@class MissionPuzzleScore
---@field solved integer
---@field attempted integer
---@field bySet table<string, {solved: integer, attempted: integer}>
---@field byTier table<string, {solved: integer, attempted: integer}>
---@field failures string[] the names of the missions that were not solved

---Plays every mission, building a fresh driver for each one.
---@param missions MissionPuzzle[]
---@param driverFor fun(mission: MissionPuzzle, match: table, stack: table): table
---@param maxFrames integer?
---@param onAttempt fun(mission: MissionPuzzle, attempt: PuzzleAttempt)? called as each puzzle finishes
---@return MissionPuzzleScore
function HeadlessMission.playMissions(missions, driverFor, maxFrames, onAttempt)
  local score = {solved = 0, attempted = 0, bySet = {}, byTier = {}, failures = {}}

  local function count(tally, key, solved)
    tally[key] = tally[key] or {solved = 0, attempted = 0}
    tally[key].attempted = tally[key].attempted + 1
    tally[key].solved = tally[key].solved + (solved and 1 or 0)
  end

  for _, mission in ipairs(missions) do
    -- A CPU that throws has caught itself out - a swap its board accepted and the engine
    -- refused, say - and that is a result to report beside the others, not the end of the run.
    local played, attempt = pcall(HeadlessMission.attempt, mission.puzzle,
                                  function(match, stack) return driverFor(mission, match, stack) end, maxFrames,
                                  {level = mission.level})
    if not played then
      attempt = {solved = false, frames = 0, reason = "crashed", garbageLeft = 0, panelsLeft = 0, rowsRevealed = 0,
                 failure = tostring(attempt)}
    end
    if onAttempt then
      onAttempt(mission, attempt)
    end
    score.attempted = score.attempted + 1
    score.solved = score.solved + (attempt.solved and 1 or 0)
    count(score.bySet, mission.set, attempt.solved)
    count(score.byTier, mission.tier, attempt.solved)
    if not attempt.solved then
      score.failures[#score.failures + 1] = mission.name
    end
  end

  return score
end

return HeadlessMission
