local class = require("common.lib.class")
local input = require("client.src.inputManager")
local GraphicsUtil = require("client.src.graphics.graphics_util")

local PADDING = 8
local BUTTON_HEIGHT = 24
local BUTTON_GAP = 6
local SCRUBBER_HEIGHT = 16
local SHIFT_STEP = 10
-- a button's room each side of its text
local BUTTON_TEXT_PADDING = 8

-- the speeds [ and ] move through; the timeline accepts anything from -8 to 16
local SPEEDS = {-8, -4, -2, -1, -0.5, -0.25, 0.25, 0.5, 1, 2, 4, 8, 16}

local STATUS_COLOR = {0.85, 0.85, 0.85, 1}
local BUTTON_COLOR = {0.3, 0.3, 0.3, 0.7}
local BUTTON_OUTLINE_COLOR = {0.5, 0.5, 0.5, 0.7}

---@param rect {x: number, y: number, width: number, height: number}
---@param x number
---@param y number
---@return boolean
local function contains(rect, x, y)
  return x >= rect.x and x < rect.x + rect.width and y >= rect.y and y < rect.y + rect.height
end

-- A button of the transport: its text in a box, which a click runs
---@class TransportButton
---@field text string
---@field x number the left of the button, in canvas pixels
---@field y number the top of the button, in canvas pixels
---@field width number
---@field height number
---@field onClick fun()

---@param button TransportButton
local function drawButton(button)
  local color, outline = BUTTON_COLOR, BUTTON_OUTLINE_COLOR
  GraphicsUtil.drawRectangle("fill", button.x, button.y, button.width, button.height, color[1], color[2], color[3], color[4])
  GraphicsUtil.drawRectangle("line", button.x, button.y, button.width, button.height, outline[1], outline[2], outline[3], outline[4])
  local font = love.graphics.getFont()
  GraphicsUtil.print(button.text, button.x + (button.width - font:getWidth(button.text)) / 2,
                     button.y + (button.height - font:getHeight()) / 2)
end

-- A click-and-drag bar under the transport buttons: the whole length is the longest track, the lighter
-- part is what has been recorded so far, and the marker is the frame every track shows
---@class Scrubber
---@field transport Transport
---@field x number the left of the bar, in canvas pixels
---@field y number the top of the bar, in canvas pixels
---@field width number
---@field height number
---@field dragging boolean
---@field wasPlaying boolean? whether the timeline played before the drag paused it
local Scrubber = class(
  ---@param self Scrubber
  function(self, options)
    self.transport = options.transport
    self.x, self.y, self.width, self.height = options.x, options.y, options.width, options.height
    self.dragging = false
  end
)

-- The frame under a canvas x coordinate
---@param x number
---@return integer
function Scrubber:getFrameAt(x)
  local total = self.transport:getTotalFrames()
  local fraction = math.max(0, math.min(1, (x - self.x) / self.width))
  return math.floor(fraction * total + 0.5)
end

---@param x number
function Scrubber:seekTo(x)
  local timeline = self.transport.timeline
  if timeline then
    timeline:seek(self:getFrameAt(x))
  end
end

---@param x number
---@param y number
function Scrubber:onTouch(x, y)
  self.dragging = true
  local timeline = self.transport.timeline
  if timeline then
    self.wasPlaying = not timeline.paused
    timeline:pause()
  end
  self:seekTo(x)
end

---@param x number
---@param y number
function Scrubber:onDrag(x, y)
  self:seekTo(x)
end

---@param x number
---@param y number
function Scrubber:onRelease(x, y)
  self:seekTo(x)
  self.dragging = false
  local timeline = self.transport.timeline
  if timeline and self.wasPlaying then
    timeline:play()
  end
  self.wasPlaying = nil
end

function Scrubber:draw()
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width, self.height, 0.2, 0.2, 0.25, 1)
  local timeline = self.transport.timeline
  local total = self.transport:getTotalFrames()
  if not timeline or total <= 0 then
    GraphicsUtil.setColor(1, 1, 1, 1)
    return
  end
  local recorded = timeline:getLastFrame() / total
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width * recorded, self.height, 0.35, 0.45, 0.6, 1)
  for _, track in ipairs(timeline.tracks) do
    if track.result and track.result.frame then
      local resultX = self.x + self.width * track.result.frame / total
      GraphicsUtil.drawRectangle("fill", resultX - 1, self.y, 2, self.height, 1, 0.6, 0.3, 1)
    end
  end
  local markerX = self.x + self.width * timeline.frame / total
  GraphicsUtil.drawRectangle("fill", markerX - 2, self.y - 3, 4, self.height + 6, 1, 1, 1, 1)
end

-- The control bar under the tracks: play, pause, step, speed and scrub, plus the re-run, cut and
-- save-solution buttons, and the keyboard shortcuts for all of them. The debugger scene draws it and
-- hands it the touches inside its rect.
---@class Transport
---@field x number the left of the bar, in canvas pixels
---@field y number the top of the bar, in canvas pixels
---@field width number
---@field height number
---@field timeline Timeline?
---@field onRerun fun()
---@field onCut fun()
---@field onSaveSolution fun()
---@field status string? a message about the last action, shown beside the buttons
---@field hasKeyboard boolean drawn with a focus outline when true
---@field buttons TransportButton[]
---@field playButton TransportButton
---@field scrubber Scrubber
---@field touchedButton TransportButton? the button a touch landed on, run when the touch ends on it
---@field isScrubbing boolean true while a touch that landed on the scrubber drags it
---@field readoutX number where the frame readout starts, right of the buttons, from the transport's left
---@field statusX number where the status message starts, right of the action buttons, from the transport's left
---@field statusY number from the transport's top
---@overload fun(options: TransportOptions): Transport
local Transport = class(
  ---@param self Transport
  ---@param options TransportOptions
  function(self, options)
    self.x, self.y, self.width, self.height = options.x, options.y, options.width, options.height
    self.timeline = options.timeline
    self.onRerun = options.onRerun
    self.onCut = options.onCut
    self.onSaveSolution = options.onSaveSolution
    self.status = nil
    self.hasKeyboard = false
    self.buttons = {}
    self.isScrubbing = false
    self:addControls()
  end
)
Transport.SPEEDS = SPEEDS

---@class TransportOptions
---@field x number
---@field y number
---@field width number
---@field height number
---@field timeline Timeline?
---@field onRerun fun()
---@field onCut fun()
---@field onSaveSolution fun()

-- Adds a button as wide as its text, or minWidth when that is wider
---@param text string
---@param x number from the transport's left
---@param y number from the transport's top
---@param onClick fun()
---@param minWidth number?
---@return TransportButton
function Transport:addButton(text, x, y, onClick, minWidth)
  local width = math.max(minWidth or 0, love.graphics.getFont():getWidth(text) + BUTTON_TEXT_PADDING * 2)
  local button = {text = text, x = self.x + x, y = self.y + y, width = width, height = BUTTON_HEIGHT, onClick = onClick}
  self.buttons[#self.buttons + 1] = button
  return button
end

-- Lays out the buttons, the scrubber and the action row
function Transport:addControls()
  local x = PADDING
  local y = PADDING
  local buttons = {
    {"|<", function() self:performKeyAction("home") end},
    {"<<", function() self:performKeyAction("[") end},
    {"<", function() self:performKeyAction("left") end},
    {"play", function() self:performKeyAction("space") end, 56},
    {">", function() self:performKeyAction("right") end},
    {">>", function() self:performKeyAction("]") end},
    {">|", function() self:performKeyAction("end") end},
  }
  for _, spec in ipairs(buttons) do
    local button = self:addButton(spec[1], x, y, spec[2], spec[3] or 30)
    if spec[1] == "play" then
      self.playButton = button
    end
    x = x + button.width + BUTTON_GAP
  end
  self.readoutX = x + PADDING

  local scrubberY = y + BUTTON_HEIGHT + PADDING
  self.scrubber = Scrubber({
    transport = self,
    x = self.x + PADDING, y = self.y + scrubberY,
    width = self.width - PADDING * 2, height = SCRUBBER_HEIGHT,
  })

  x = PADDING
  y = scrubberY + SCRUBBER_HEIGHT + PADDING
  local actions = {
    {"Re-run working copy", function() self.onRerun() end},
    {"Cut puzzle", function() self.onCut() end},
    {"Save my run as solution", function() self.onSaveSolution() end},
  }
  for _, spec in ipairs(actions) do
    local button = self:addButton(spec[1], x, y, spec[2])
    x = x + button.width + BUTTON_GAP
  end
  self.statusX = x + PADDING
  self.statusY = y + 4
end

-- Fits the transport and its scrubber to a new width, as the plan panel comes and goes beside it
---@param width number
function Transport:setWidth(width)
  self.width = width
  self.scrubber.width = width - PADDING * 2
end

---@param timeline Timeline?
function Transport:setTimeline(timeline)
  self.timeline = timeline
end

-- Shows a message about the last action beside the buttons
---@param text string?
function Transport:setStatus(text)
  self.status = text
end

-- The length the scrubber spans: the longest finished track, or what has been recorded so far
---@return integer
function Transport:getTotalFrames()
  local timeline = self.timeline
  if not timeline then
    return 0
  end
  local total = timeline:getLastFrame()
  for _, track in ipairs(timeline.tracks) do
    total = math.max(total, track.frameCount or 0)
  end
  return total
end

-- The next speed on the ladder in a direction, from wherever the current speed sits
---@param speed number
---@param direction integer 1 faster, -1 slower
---@return number
function Transport.getNextSpeed(speed, direction)
  if direction > 0 then
    for _, candidate in ipairs(SPEEDS) do
      if candidate > speed then
        return candidate
      end
    end
    return SPEEDS[#SPEEDS]
  end
  for i = #SPEEDS, 1, -1 do
    if SPEEDS[i] < speed then
      return SPEEDS[i]
    end
  end
  return SPEEDS[1]
end

---@return boolean
local function shiftHeld()
  local keys = input.allKeys
  return (keys.isDown["lshift"] or keys.isPressed["lshift"] or keys.isDown["rshift"] or keys.isPressed["rshift"]) and true or false
end

-- Does what a key or its button does to the timeline
---@param key string
---@param shift boolean?
---@return boolean used
function Transport:performKeyAction(key, shift)
  local timeline = self.timeline
  if not timeline then
    return false
  end
  local step = shift and SHIFT_STEP or 1
  if key == "space" then
    if timeline.paused then
      timeline:play()
    else
      timeline:pause()
    end
  elseif key == "left" then
    timeline:step(-step)
  elseif key == "right" then
    timeline:step(step)
  elseif key == "[" then
    timeline:setSpeed(Transport.getNextSpeed(timeline.speed, -1))
  elseif key == "]" then
    timeline:setSpeed(Transport.getNextSpeed(timeline.speed, 1))
  elseif key == "home" then
    timeline:seek(0)
  elseif key == "end" then
    timeline:seek(timeline:getLastFrame())
  else
    return false
  end
  return true
end

-- Space plays or pauses, left and right step (ten frames with shift), [ and ] change speed, home and end jump
---@param key string a love key name
---@param shift boolean? whether shift is held; read from the input manager when nil
---@return boolean used
function Transport:handleKey(key, shift)
  if shift == nil then
    shift = shiftHeld()
  end
  return self:performKeyAction(key, shift)
end

---@return string
function Transport:getReadout()
  local timeline = self.timeline
  if not timeline then
    return "nothing open"
  end
  local total = self:getTotalFrames()
  local recorded = timeline:getLastFrame()
  local text = string.format("frame %d / %d   speed %gx", timeline.frame, total, timeline.speed)
  if recorded < total then
    text = text .. string.format("   recorded to %d", recorded)
  end
  return text
end

-- Names the play button for what a click on it does now
function Transport:update()
  self.playButton.text = (self.timeline and not self.timeline.paused) and "pause" or "play"
end

-- A touch on the scrubber seeks and drags it; one on a button runs the button when it ends there
---@param x number
---@param y number
function Transport:onTouch(x, y)
  if contains(self.scrubber, x, y) then
    self.isScrubbing = true
    self.scrubber:onTouch(x, y)
    return
  end
  for _, button in ipairs(self.buttons) do
    if contains(button, x, y) then
      self.touchedButton = button
      return
    end
  end
end

---@param x number
---@param y number
function Transport:onDrag(x, y)
  if self.isScrubbing then
    self.scrubber:onDrag(x, y)
  end
end

---@param x number
---@param y number
function Transport:onRelease(x, y)
  if self.isScrubbing then
    self.isScrubbing = false
    self.scrubber:onRelease(x, y)
  elseif self.touchedButton and contains(self.touchedButton, x, y) then
    self.touchedButton.onClick()
  end
  self.touchedButton = nil
end

function Transport:draw()
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width, self.height, 0, 0, 0, 0.6)
  for _, button in ipairs(self.buttons) do
    drawButton(button)
  end
  self.scrubber:draw()
  GraphicsUtil.print(self:getReadout(), self.x + self.readoutX, self.y + PADDING + 4)
  if self.status then
    local limit = self.width - self.statusX - PADDING
    GraphicsUtil.printf(self.status, self.x + self.statusX, self.y + self.statusY, limit, "left", STATUS_COLOR)
  end
  if self.hasKeyboard then
    GraphicsUtil.drawRectangle("line", self.x + 1, self.y + 1, self.width - 2, self.height - 2, 0.4, 0.6, 1, 0.8)
  end
  GraphicsUtil.setColor(1, 1, 1, 1)
end

return Transport
