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
local GameModes = require("common.data.GameModes")
local InputCompression = require("common.data.InputCompression")
local LevelPresets = require("common.data.LevelPresets")
local Player = require("client.src.Player")
local puzzlePaths = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzlePaths")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

local puzzleCapture = {}

-- Every frame. The game runs at sixty and the techniques here are timed in frames, so an animation
-- that skips half of them is not showing what happened.
local FRAME_STEP = 1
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
---
---Pop effects are turned off for the recording, not for how they look but because queueing a card
---with them on reaches for a burst image that not every character ships, and the character comes
---from whatever the config happens to say. The cards themselves stay: what they announce - +5, x3 -
---is the whole point of the board.
---@param puzzle Puzzle
---@return ClientMatch
local function clientMatchFor(puzzle)
  local player = Player.createLocalPlayerFromConfig()
  -- not local: a local stack sends its own inputs and would fight the recorded ones
  player.isLocal = false
  player:setStyle(GameModes.Styles.MODERN)
  player:setLevel(PUZZLE_LEVEL)
  player:setLevelData(LevelPresets.getModern(PUZZLE_LEVEL))
  player.playerNumber = 1
  -- The config normally says __RandomCharacter, which draws each puzzle's garbage in whatever art
  -- that character ships - so a set recorded that way jumps between three of them from one board to
  -- the next. Esme is the one the guide is written by, so the garbage looks the same throughout.
  player:setCharacter("PA_Esme")

  config.popfx = false

  local clientMatch = ClientMatch.createFromGameMode({player}, puzzle:toGameMode(), puzzle:toPanelSource(false), false)
  clientMatch:start()

  for _, stack in ipairs(clientMatch.stacks) do
    -- Garbage is drawn from textures a character prerenders when its graphics are loaded in full,
    -- which normally happens when a room loads the players' characters. Nothing here is a room, so
    -- a puzzle with garbage in it would otherwise reach for prerenders that were never made.
    if stack.character and not next(stack.character.garbagePrerenders or {}) then
      stack.character:graphics_init(true, false)
    end

    -- The character portrait fills the empty half of the playfield and is the most eye catching
    -- thing in the frame, which is the wrong thing for a picture of a technique to be about.
    -- Silenced on the instance rather than in the client, because the client is right to draw it.
    stack.drawCharacter = function() end

    -- The board jitters when garbage lands. Shake is a camera effect rather than a technique, and
    -- it is also what makes a recording heavy: an animation can encode a board where little
    -- changed, but not one that is being moved up and down a few pixels every frame.
    stack.currentShakeOffset = function() return 0 end
  end

  return clientMatch
end

-- One canvas for the whole run. A new one per frame is a texture allocation per frame, which for a
-- capture of every puzzle is tens of thousands of them.
local canvas = nil

---How far left of the stack's frame the multibar reaches, in pixels.
---
---The health bar's frame is the furthest thing out, and where its left edge lands is three theme
---values rather than a number: a v3 theme puts it at -51 where the default puts it at -17, and the
---frame it draws is a different image at a different scale. So it is asked of the same call the game
---draws the frame with, rather than guessed at - a guess that comes up short crops the multibar out
---of the very picture it was added to show, and love writes that crop without complaining.
---@param stack PlayerStack
---@return number
local function multibarMargin(stack)
  local absolute = stack.theme.multibar_is_absolute
  local frame = absolute and stack.assets.multibar.frameAbsolute or stack.assets.multibar.frameRelative
  local scale = absolute and stack.theme.healthbar_frame_Scale * (stack.gfxScale / 3) or stack.theme.healthbar_frame_Scale
  -- drawLabel shifts a label left by its full width for the stack drawn on the right, and not at all
  -- for the one on the left
  local widthShift = stack.multiplication > 0 and 1 or 0
  local left = stack:labelOriginXWithOffset(stack.theme.healthbar_frame_Pos, scale, false, frame:getWidth(), widthShift, false)

  return math.ceil(math.max(0, stack.frameOriginX * stack.gfxScale - left))
end

---One frame of the stack, drawn the way the game draws it, into an image of just the stack, or of
---the stack and the multibar beside it.
---@param stack PlayerStack
---@param path string
---@param withMultibar boolean? whether the stop time and health bars are in the picture
local function captureFrame(stack, path, withMultibar)
  local scale = stack.gfxScale
  local margin = withMultibar and multibarMargin(stack) or 0
  local width, height = stack.baseWidth * scale + margin, stack.baseHeight * scale
  if canvas == nil or canvas:getWidth() ~= width or canvas:getHeight() ~= height then
    canvas = love.graphics.newCanvas(width, height)
  end

  love.graphics.setCanvas(canvas)
  love.graphics.clear(0.05, 0.05, 0.07, 1)
  love.graphics.push("transform")
  -- The stack draws itself at its position on a full screen, so the whole thing is shifted back to
  -- the origin - and the same shift is handed to render, because the scissor it sets is in canvas
  -- coordinates and would otherwise clip everything away.
  local offsetX, offsetY = margin - stack.frameOriginX * scale, -stack.frameOriginY * scale
  love.graphics.translate(offsetX, offsetY)
  stack:render(false, offsetX, offsetY)
  if withMultibar then
    -- The game draws it with the rest of the HUD, from the scene rather than from the stack.
    stack:drawMultibar()
  end
  love.graphics.pop()
  love.graphics.setCanvas()

  canvas:newImageData():encode("png", path)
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
  local clientMatch = clientMatchFor(puzzle)
  local stack = clientMatch.stacks[1]
  ---@cast stack PlayerStack
  stack.engine:setMaxRunsPerFrame(1)
  stack.engine:receiveConfirmedInput(inputs .. string.rep("A", TAIL_FRAMES))

  love.filesystem.createDirectory(directory)

  local frames = 0
  local lastClock = -1
  while stack.engine.clock < #inputs + TAIL_FRAMES and not clientMatch.engine:hasEnded() do
    if stack.engine.clock == lastClock then
      break
    end
    lastClock = stack.engine.clock
    if stack.engine.clock % FRAME_STEP == 0 then
      captureFrame(stack, string.format("%s/%05d.png", directory, stack.engine.clock), withMultibar)
      frames = frames + 1
    end
    clientMatch:run()
  end

  return frames
end

---Films one puzzle's recorded solution.
---@param puzzle Puzzle
---@param directory string where the frames go, inside love's save directory
---@return integer frames
local function capturePuzzle(puzzle, directory)
  return puzzleCapture.film(puzzle, InputCompression.decompressInputString2(puzzle.solution), directory)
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
      local directory = "capture/" .. puzzlePaths.puzzlePath(entry.setPath, entry.ordinal)
      local ok, frames = pcall(capturePuzzle, entry.puzzle, directory)
      captured[#captured + 1] = {set = name, index = index, directory = directory,
                                 frames = ok and frames or 0, error = not ok and tostring(frames) or nil}
    end
  end

  return captured
end

return puzzleCapture
