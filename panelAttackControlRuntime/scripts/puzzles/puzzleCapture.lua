-- Records a puzzle's recorded solution as frames drawn by the game itself.
--
-- Run it with:
--   panelAttackControl puzzles/capture [--set=<set name fragment | puzzle number>] [--one]
--
-- The frames are the client's own rendering - real panels, real garbage, the cursor where the
-- solution put it - written as png into love's save directory, one directory per puzzle. What they
-- are for is looking at a technique rather than reading coordinates for it: assembled into a gif
-- they are the solution playing, which is how the puzzles are meant to be understood.
local ClientMatch = require("client.src.ClientMatch")
local InputCompression = require("common.data.InputCompression")
local json = require("common.lib.dkjson")
local filming = require("tools.panelAttackControlRuntime.scripts.lib.filming")
local puzzlePaths = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzlePaths")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

local puzzleCapture = {}

-- How long to keep filming after the last input, so the final cascade is on screen rather than
-- cut off halfway through popping.
local TAIL_FRAMES = 90
-- The level the puzzles were recorded at, and the one the game forces when it plays a solution
-- back. Pop, flash and hover timings all come off it.
local PUZZLE_LEVEL = 10

---@param puzzleSet PuzzleSet
---@param path string[]
---@param out table[]
local function collectPuzzles(puzzleSet, path, out)
  local here = {}
  for i, name in ipairs(path) do
    here[i] = name
  end
  here[#here + 1] = puzzleSet.localizedSetName or puzzleSet.setName

  for _, puzzle in ipairs(puzzleSet.puzzles or {}) do
    out[#out + 1] = {puzzle = puzzle, path = here}
  end
  for _, child in ipairs(puzzleSet.puzzleSets or {}) do
    collectPuzzles(child, here, out)
  end
end

---A client match holding the puzzle, with a stack that can be drawn.
---@param puzzle Puzzle
---@return ClientMatch
local function startClientMatch(puzzle)
  local player = filming.createReplayPlayer(PUZZLE_LEVEL)
  local clientMatch = ClientMatch.createFromGameMode({player}, puzzle:toGameMode(), puzzle:toPanelSource(false), false)
  clientMatch:start()
  filming.prepareForFilming(clientMatch)

  return clientMatch
end

---Films a puzzle being played by whatever pressed the buttons.
---
---Split out from the solution capture because the interesting recording is not always the recorded
---one: a computer player's line through the same board is the thing to look at when it loses, and
---it is only worth looking at drawn the way the game draws it. Same board, same level, same
---renderer - only the input string differs.
---@param puzzle Puzzle
---@param inputs string one character per frame, already decompressed
---@param directory string where the frames go, inside love's save directory
---@param withMultibar boolean? whether the stop time and health bars are in the picture
---@return integer frames
function puzzleCapture.film(puzzle, inputs, directory, withMultibar)
  return filming.record(startClientMatch(puzzle), inputs .. string.rep("A", TAIL_FRAMES), directory,
                        {withMultibar = withMultibar, withInputs = withMultibar and filming.canShowInputsLeft()})
end

---Films one puzzle's recorded solution: the board alone, without the frame around it or the wall
---under it, and where the board's cells are in a frame, so the guide can cut a clip to the board.
---@param puzzle Puzzle
---@param directory string where the frames go, inside love's save directory
---@return integer frames
local function capturePuzzle(puzzle, directory)
  -- a shorter film than the last would otherwise leave the old one's last frames behind it
  for _, name in ipairs(love.filesystem.getDirectoryItems(directory)) do
    love.filesystem.remove(directory .. "/" .. name)
  end
  local clientMatch = startClientMatch(puzzle)
  local stack = clientMatch.stacks[1]
  stack.drawFrame = function() end
  stack.drawWall = function() end
  local displacement = stack.engine.displacement
  local inputs = InputCompression.decompressInputString2(puzzle.solution) .. string.rep("A", TAIL_FRAMES)
  local frames = filming.record(clientMatch, inputs, directory)
  love.filesystem.write(directory .. "/frame.json", json.encode({
    scale = stack.gfxScale,
    panelX = stack.panelOriginXOffset,
    panelY = stack.panelOriginYOffset,
    displacement = displacement,
  }))
  return frames
end

---Films every puzzle whose set name contains the fragment, or every puzzle there is.
---
---One directory per puzzle, numbered by the same enumeration the study uses, so a directory and a
---study entry with the same number are the same puzzle.
---@param fragment string? a set name fragment, or a puzzle number to film only that puzzle
---@param onePerSet boolean? film only the first puzzle of each set rather than all of them
---@return table[] captured each {set, index, directory, frames}
function puzzleCapture.run(fragment, onePerSet)
  local sets = solutionReplay.loadSets()
  local collected = {}
  for _, set in ipairs(sets) do
    collectPuzzles(set, {}, collected)
  end
  collected = puzzlePaths.locate(collected)

  -- A number rather than a name films exactly that puzzle, which is how one recording gets redone
  -- without disturbing the others in its set.
  local onlyIndex = tonumber(fragment)

  local captured = {}
  local seen = {}
  for index, entry in ipairs(collected) do
    local name = table.concat(entry.path, " / ")
    local matchesSet = (not fragment) or name:find(fragment, 1, true) ~= nil
    local wanted = entry.puzzle.solution
      and ((onlyIndex and index == onlyIndex) or ((not onlyIndex) and matchesSet))
      and not (onePerSet and seen[name])
    if wanted then
      seen[name] = true
      local directory = "capture/" .. puzzlePaths.getPuzzlePath(entry.setPath, entry.ordinal)
      local ok, frames = pcall(capturePuzzle, entry.puzzle, directory)
      captured[#captured + 1] = {set = name, index = index, directory = directory,
                                 frames = ok and frames or 0, error = not ok and tostring(frames) or nil}
    end
  end

  return captured
end

return puzzleCapture
