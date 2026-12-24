-- The one way a game is filmed: recorded inputs replayed through a client match, a PNG per frame.
--
-- Puzzle solutions, a CPU's missions and a CPU's training games are all filmed through this, so a
-- picture of one reads the same as a picture of another: the same dressing, the same stop time bar,
-- the same strip of inputs left.
-- the CPU arena's input allowance, which only a checkout with a computer player has; the strip of inputs left needs it
local hasInputBudget, InputBudget = pcall(require, "common.engine.computerPlayers.InputBudget")
local Player = require("client.src.Player")
local Telegraph = require("client.src.graphics.Telegraph")
local levelPreset = require("tools.panelAttackControlRuntime.scripts.lib.levelPreset")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")

local filming = {}

-- the color behind the board in every frame filmed
filming.BACKGROUND = {0.05, 0.05, 0.07}

local STRIP_HEIGHT = 44
local GAUGE_HEIGHT = 16
-- the telegraph's icons and the padding either side of them, above the stack's frame
local TELEGRAPH_SPACE = 20

-- One canvas for the whole run. A new one per frame is a texture allocation per frame, which for a
-- capture of every puzzle is tens of thousands of them.
local canvas = nil

---The player whose stack replays a recording.
---@param level integer
---@return Player
function filming.createReplayPlayer(level)
  local player = Player.createLocalPlayerFromConfig()
  -- not local: a local stack sends its own inputs and would fight the recorded ones
  player.isLocal = false
  levelPreset.hold(player, level)
  player:setInputMethod("controller")
  player.playerNumber = 1
  -- The config normally says __RandomCharacter, which draws each film's garbage in whatever art
  -- that character ships - so a set recorded that way jumps between three of them from one board to
  -- the next. Esme is the one the guide is written by, so the garbage looks the same throughout.
  player:setCharacter("PA_Esme")

  return player
end

---Makes a started match's stacks fit to be filmed outside a room.
---@param clientMatch ClientMatch
function filming.prepareForFilming(clientMatch)
  -- Queueing a card with pop effects on reaches for a burst image that not every character ships.
  -- The cards themselves stay: what they announce - +5, x3 - is the whole point of the board.
  config.popfx = false
  for _, stack in ipairs(clientMatch.stacks) do
    -- Garbage is drawn from textures a character prerenders when its graphics are loaded in full,
    -- which normally happens when a room loads the players' characters. Nothing here is a room, so
    -- a board with garbage in it would otherwise reach for prerenders that were never made.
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
end

---How far left and right of the stack's frame the multibar reaches, in pixels.
---
---The health bar's frame is the furthest thing out, and where it lands is three theme values and the
---side the stack is drawn on: a v3 theme puts it at -51 where the default puts it at -17, and a
---training game draws its player on the right, which mirrors the bar to the stack's right. So it is
---asked of the same call the game draws the frame with, rather than guessed at - a guess that comes
---up short crops the multibar out of the very picture it was added to show.
---@param stack PlayerStack
---@return number left
---@return number right
local function getMultibarMargins(stack)
  local absolute = stack.theme.multibar_is_absolute
  local frame = absolute and stack.assets.multibar.frameAbsolute or stack.assets.multibar.frameRelative
  local scale = absolute and stack.theme.healthbar_frame_Scale * (stack.gfxScale / 3) or stack.theme.healthbar_frame_Scale
  -- drawLabel shifts a label left by its full width for the stack drawn on the right, and not at all
  -- for the one on the left
  local widthShift = stack.multiplication > 0 and 1 or 0
  local left = stack:labelOriginXWithOffset(stack.theme.healthbar_frame_Pos, scale, false, frame:getWidth(), widthShift, false)
  local right = left + frame:getWidth() * scale
  local stackLeft = stack.frameOriginX * stack.gfxScale
  local stackRight = stackLeft + stack.baseWidth * stack.gfxScale

  return math.ceil(math.max(0, stackLeft - left)), math.ceil(math.max(0, right - stackRight))
end

---The stack in the match sending its garbage to this one - itself in vs self, the attack engine's in
---training - whose telegraph the game draws above it.
---@param clientMatch ClientMatch
---@param stack PlayerStack
---@return (PlayerStack|ChallengeModePlayerStack)?
function filming.findSender(clientMatch, stack)
  for _, other in ipairs(clientMatch.stacks) do
    if other.garbageTarget == stack then
      return other
    end
  end
end

---How far above the stack's frame a picture of it reaches, in the game's own pixels: room for the
---telegraph of the garbage sent to it, when there is a sender.
---@param sender (PlayerStack|ChallengeModePlayerStack)?
---@return integer
function filming.getSpaceAbove(sender)
  return sender and TELEGRAPH_SPACE or 0
end

---How far left of the stack's frame a picture of it reaches, in the picture's pixels: room for the
---multibar when it is asked for.
---@param stack PlayerStack
---@param withMultibar boolean?
---@return number
function filming.getSpaceLeft(stack, withMultibar)
  return withMultibar and (getMultibarMargins(stack)) or 0
end

---One frame of the stack, drawn the way the game draws it, into an image of just the stack, or of
---the stack with the multibar beside it and a strip under it.
---@param stack PlayerStack
---@param path string
---@param withMultibar boolean? whether the stop time and health bars are in the picture
---@param strip fun(width: number, top: number)? draws the strip under the stack
---@param sender (PlayerStack|ChallengeModePlayerStack)? the stack whose garbage on its way to this one is drawn above it, as the match draws it
function filming.captureFrame(stack, path, withMultibar, strip, sender)
  local scale = stack.gfxScale
  local left, right = 0, 0
  if withMultibar then
    left, right = getMultibarMargins(stack)
  end
  local above = filming.getSpaceAbove(sender) * scale
  local width, height = stack.baseWidth * scale + left + right, above + stack.baseHeight * scale + (strip and STRIP_HEIGHT or 0)
  if canvas == nil or canvas:getWidth() ~= width or canvas:getHeight() ~= height then
    canvas = love.graphics.newCanvas(width, height)
  end

  love.graphics.setCanvas(canvas)
  love.graphics.clear(filming.BACKGROUND[1], filming.BACKGROUND[2], filming.BACKGROUND[3], 1)
  love.graphics.push("transform")
  -- The stack draws itself at its position on a full screen, so the whole thing is shifted back to
  -- the origin - and the same shift is handed to render, because the scissor it sets is in canvas
  -- coordinates and would otherwise clip everything away.
  local offsetX, offsetY = left - stack.frameOriginX * scale, above - stack.frameOriginY * scale
  love.graphics.translate(offsetX, offsetY)
  stack:render(false, offsetX, offsetY)
  if withMultibar then
    -- The game draws it with the rest of the HUD, from the scene rather than from the stack.
    stack:drawMultibar()
  end
  if above > 0 then
    Telegraph:render(sender, stack)
  end
  love.graphics.pop()
  if strip then
    strip(width, height - STRIP_HEIGHT)
  end
  love.graphics.setCanvas()

  canvas:newImageData():encode("png", path)
end

---The strip under the stack: the frame, the stop time, and how many inputs the game's allowance has left.
---
---The allowance is counted again here from the inputs themselves, the way the game counts them, so
---it is right for any recording - a CPU's or a person's.
---@param stack PlayerStack
---@return fun(width: number, top: number) strip
---@return fun(input: string, clock: integer) pressed to be told every input as it is played
local function makeInputStrip(stack)
  local budget = InputBudget.standard()
  local ages = {}
  local function strip(width, top)
    local clock = stack.engine.clock
    ages = budget:ages(clock, ages)
    local inputsLeft = math.max(0, budget.limit - #ages)
    local x, gaugeWidth = 8, width - 16
    love.graphics.setColor(0, 0, 0, 1)
    love.graphics.rectangle("fill", 0, top, width, STRIP_HEIGHT)
    love.graphics.setColor(0.35, 0.7, 1, 1)
    love.graphics.rectangle("fill", x, top + 4, gaugeWidth * inputsLeft / budget.limit, GAUGE_HEIGHT)
    love.graphics.setColor(1, 1, 1, 0.9)
    love.graphics.rectangle("line", x, top + 4, gaugeWidth, GAUGE_HEIGHT)
    love.graphics.print(string.format("frame %d   %d of %d inputs left   stop %d", clock, inputsLeft, budget.limit,
                                      (stack.engine.stop_time or 0) + (stack.engine.pre_stop_time or 0)), x, top + GAUGE_HEIGHT + 8)
    love.graphics.setColor(1, 1, 1, 1)
  end

  return strip, function(input, clock)
    budget:press(input, clock)
  end
end

-- Whether a film can have the strip of inputs left under it, which needs a checkout with the CPU's InputBudget
---@return boolean
function filming.canShowInputsLeft()
  return hasInputBudget
end

---@class FilmingOptions
---@field from integer? the first frame filmed, 0 by default
---@field to integer? the last frame filmed, the end of the inputs by default
---@field withMultibar boolean? whether the stop time and health bars are in the picture
---@field withInputs boolean? whether the strip of inputs left is under the picture
---@field withTelegraph boolean? whether the garbage sent to the stack is shown above it
---@field withEndFrame boolean? whether the board a match ended on is filmed too, inside `to`

---Films a started, dressed match's first stack playing the inputs.
---@param clientMatch ClientMatch
---@param inputs string one character per frame, already decompressed
---@param directory string where the frames go, inside love's save directory
---@param options FilmingOptions?
---@return integer frames
function filming.record(clientMatch, inputs, directory, options)
  options = options or {}
  local stack = matchStacks.getPlayerStack(clientMatch)
  local from, to = options.from or 0, options.to or #inputs
  stack.engine:setMaxRunsPerFrame(1)
  stack.engine:receiveConfirmedInput(inputs)
  love.filesystem.createDirectory(directory)

  local sender = options.withTelegraph and filming.findSender(clientMatch, stack) or nil
  local strip, pressed
  if options.withInputs then
    assert(hasInputBudget, "the strip of inputs left needs the CPU's InputBudget, which this checkout does not have")
    strip, pressed = makeInputStrip(stack)
  end
  local frames = 0
  while stack.engine.clock < to and not clientMatch.engine:hasEnded() do
    local clock = stack.engine.clock
    if clock >= from then
      filming.captureFrame(stack, string.format("%s/%05d.png", directory, clock), options.withMultibar, strip, sender)
      frames = frames + 1
    end
    if pressed then
      pressed(inputs:sub(clock + 1, clock + 1), clock)
    end
    clientMatch:run()
    if stack.engine.clock == clock then
      break
    end
  end
  -- the frame the match ended on is the board as the player is left looking at it
  if options.withEndFrame and clientMatch.engine:hasEnded() and stack.engine.clock >= from and stack.engine.clock < to then
    filming.captureFrame(stack, string.format("%s/%05d.png", directory, stack.engine.clock), options.withMultibar, strip, sender)
    frames = frames + 1
  end

  return frames
end

return filming
