-- Shared by the puzzle scripts: loading the bundled puzzles, playing a recorded solution through the
-- real client match, and saying what the solution made in the words goals are written in.
local ClientMatch = require("client.src.ClientMatch")
local GameModes = require("common.data.GameModes")
local LevelPresets = require("common.data.LevelPresets")
local Player = require("client.src.Player")
local PuzzleSet = require("client.src.PuzzleSet")

local solutionReplay = {}

-- where the game keeps the puzzles it ships, for every script that reads them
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
    out[#out + 1] = {puzzle = puzzle, name = here[#here] .. " #" .. ordinal, setName = here[#here], ordinal = ordinal}
  end
  for _, child in ipairs(puzzleSet.puzzleSets or {}) do
    collectPuzzles(child, here, out)
  end
end

---The puzzle sets the game ships, as PuzzleSet reads them.
---@return PuzzleSet[]
function solutionReplay.loadSets()
  return PuzzleSet.loadFromFile(PUZZLE_FILE)
end

---@return {puzzle: Puzzle, name: string, setName: string, ordinal: integer}[]
function solutionReplay.bundledPuzzles()
  local collected = {}
  for _, set in ipairs(solutionReplay.loadSets()) do
    collectPuzzles(set, {}, collected)
  end
  return collected
end

---What a stack made, written the way goals are: every finished chain by the size it ended at and
---every combo by its size, in size order.
---
---Shared, because a study proposing goals and a watch reporting them are describing the same board,
---and two spellings of the same goal is two answers to what the solution did.
---@param tally table the engine's ChainComboTally
---@return string[]
function solutionReplay.goalsMade(tally)
  local goals = {}
  for _, kind in ipairs({{counts = tally.chains, prefix = "x"}, {counts = tally.combos, prefix = "+"}}) do
    local sizes = {}
    for size in pairs(kind.counts) do
      sizes[#sizes + 1] = size
    end
    table.sort(sizes)
    for _, size in ipairs(sizes) do
      for _ = 1, kind.counts[size] do
        goals[#goals + 1] = kind.prefix .. size
      end
    end
  end

  return goals
end

---Play a puzzle's recorded solution to the end of the match.
---@param puzzle Puzzle
---@param inputs string one character per frame, already decompressed
---@return Stack engine the stack as the solution left it
---@return integer? wonOnFrame nil if the solution did not win
function solutionReplay.play(puzzle, inputs)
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
    return stack.engine, stack.engine.clock
  end
  return stack.engine, nil
end

return solutionReplay
