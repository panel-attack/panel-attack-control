--- Replay every bundled puzzle's recorded solution and report the ones it no longer beats
--- A recorded solution is the puzzle's own proof that it is solvable, so one that stops winning is
--- either a broken puzzle or a rule change nobody meant to make.
--- @flag verbose  List every puzzle, not only the failures
local ClientMatch = require("client.src.ClientMatch")
local GameModes = require("common.data.GameModes")
local InputCompression = require("common.data.InputCompression")
local LevelPresets = require("common.data.LevelPresets")
local Player = require("client.src.Player")
local PuzzleSet = require("client.src.PuzzleSet")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")

local PUZZLE_FILE = "client/assets/default_data/puzzles/Puzzles.json"
-- how long to keep running after the last input, so a puzzle won by the final cascade still gets
-- the frames to finish popping before it is called a loss
local TAIL_FRAMES = 1800
-- the level the solutions were recorded at
local PUZZLE_LEVEL = 10

---@param puzzleSet PuzzleSet
---@param path string[]
---@param out table[]
local function collectPuzzles(puzzleSet, path, out)
  local here = {}
  for i, name in ipairs(path) do
    here[i] = name
  end
  here[#here + 1] = puzzleSet.setName

  for ordinal, puzzle in ipairs(puzzleSet.puzzles or {}) do
    out[#out + 1] = {puzzle = puzzle, name = here[#here] .. " #" .. ordinal}
  end
  for _, child in ipairs(puzzleSet.puzzleSets or {}) do
    collectPuzzles(child, here, out)
  end
end

---Play a puzzle's recorded solution and say which frame it was won on.
---@param puzzle Puzzle
---@param inputs string one character per frame, already decompressed
---@return integer? wonOnFrame nil if the solution did not win
local function winFrame(puzzle, inputs)
  local player = Player.createLocalPlayerFromConfig()
  -- not local: a local stack sends its own inputs and would fight the recorded ones
  player.isLocal = false
  player:setStyle(GameModes.Styles.MODERN)
  player:setLevel(PUZZLE_LEVEL)
  player:setLevelData(LevelPresets.getModern(PUZZLE_LEVEL))
  player.playerNumber = 1
  -- queueing a card with pop effects on reaches for a burst image that not every character ships
  config.popfx = false

  local match = ClientMatch.createFromGameMode({player}, puzzle:toGameMode(), puzzle:toPanelSource(false), false)
  match:start()
  local stack = match.stacks[1]
  stack.engine:setMaxRunsPerFrame(1)
  stack.engine:receiveConfirmedInput(inputs .. string.rep("A", TAIL_FRAMES))

  while not match.engine:hasEnded() and stack.engine.clock < #inputs + TAIL_FRAMES do
    local before = stack.engine.clock
    match:run()
    if stack.engine.clock == before then
      break
    end
  end

  if match.engine:hasEnded() and stack.engine.game_over_clock <= 0 and not match.engine.aborted then
    return stack.engine.clock
  end
end

return function(bot)
  local collected = {}
  quietLogging.quietly(function()
    for _, set in ipairs(PuzzleSet.loadFromFile(PUZZLE_FILE)) do
      collectPuzzles(set, {}, collected)
    end
  end)

  local withSolution, won, failures = 0, 0, {}
  for _, entry in ipairs(collected) do
    if entry.puzzle.solution then
      withSolution = withSolution + 1
      local inputs = InputCompression.decompressInputString2(entry.puzzle.solution)
      local frame
      quietLogging.quietly(function()
        frame = winFrame(entry.puzzle, inputs)
      end)
      if frame then
        won = won + 1
        if bot:arg("verbose") then
          bot:log(string.format("  %-46s %-12s won %4d of %4d", entry.name, entry.puzzle.startTiming, frame, #inputs))
        end
      else
        failures[#failures + 1] = string.format("  %-46s %-12s LOST, solution is %d frames",
                                                entry.name, entry.puzzle.startTiming, #inputs)
      end
    end
  end

  for _, failure in ipairs(failures) do
    bot:log(failure)
  end
  bot:log(#collected .. " puzzles loaded, " .. withSolution .. " with a recorded solution, " .. won .. " of those still won")
  if won < withSolution then
    bot:fail(withSolution - won .. " recorded solutions no longer beat their puzzle")
  end
end
