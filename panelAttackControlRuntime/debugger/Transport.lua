local class = require("common.lib.class")
local ui = require("client.src.ui")
local input = require("client.src.inputManager")
local GraphicsUtil = require("client.src.graphics.graphics_util")

local PADDING = 8
local BUTTON_HEIGHT = 24
local BUTTON_GAP = 6
local SCRUBBER_HEIGHT = 16
local SHIFT_STEP = 10

-- the speeds [ and ] move through; the timeline accepts anything from -8 to 16
local SPEEDS = {-8, -4, -2, -1, -0.5, -0.25, 0.25, 0.5, 1, 2, 4, 8, 16}

local STATUS_COLOR = {0.85, 0.85, 0.85, 1}

-- A click-and-drag bar under the transport buttons: the whole length is the longest track, the lighter
-- part is what has been recorded so far, and the marker is the frame every track shows
---@class Scrubber : UiElement
---@field transport Transport
---@field dragging boolean
---@field wasPlaying boolean? whether the timeline played before the drag paused it
local Scrubber = class(
  ---@param self Scrubber
  function(self, options)
    self.transport = options.transport
    self.dragging = false
  end,
  ui.UiElement
)
Scrubber.TYPE = "Scrubber"

-- The frame under a canvas x coordinate
---@param x number
---@return integer
function Scrubber:frameAt(x)
  local screenX = self:getScreenPos()
  local total = self.transport:totalFrames()
  local fraction = math.max(0, math.min(1, (x - screenX) / self.width))
  return math.floor(fraction * total + 0.5)
end

---@param x number
function Scrubber:seekTo(x)
  local timeline = self.transport.timeline
  if timeline then
    timeline:seek(self:frameAt(x))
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

function Scrubber:drawSelf()
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width, self.height, 0.2, 0.2, 0.25, 1)
  local timeline = self.transport.timeline
  local total = self.transport:totalFrames()
  if not timeline or total <= 0 then
    GraphicsUtil.setColor(1, 1, 1, 1)
    return
  end
  local recorded = timeline:lastFrame() / total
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
-- save-solution buttons, and the keyboard shortcuts for all of them
---@class Transport : UiElement
---@field timeline Timeline?
---@field onRerun fun()
---@field onCut fun()
---@field onSaveSolution fun()
---@field status string? a message about the last action, shown beside the buttons
---@field hasKeyboard boolean drawn with a focus outline when true
---@field playButton TextButton
---@field scrubber Scrubber
---@field readoutX number where the frame readout starts, right of the buttons
---@field statusX number where the status message starts, right of the action buttons
---@field statusY number
---@overload fun(options: TransportOptions): Transport
local Transport = class(
  ---@param self Transport
  ---@param options TransportOptions
  function(self, options)
    self.timeline = options.timeline
    self.onRerun = options.onRerun
    self.onCut = options.onCut
    self.onSaveSolution = options.onSaveSolution
    self.status = nil
    self.hasKeyboard = false
    self:addControls()
  end,
  ui.UiElement
)
Transport.TYPE = "Transport"
Transport.SPEEDS = SPEEDS

---@class TransportOptions : UiElementOptions
---@field timeline Timeline?
---@field onRerun fun()
---@field onCut fun()
---@field onSaveSolution fun()

---@param text string
---@param x number
---@param y number
---@param onClick fun()
---@param minWidth number?
---@return TextButton
function Transport:addButton(text, x, y, onClick, minWidth)
  local button = ui.TextButton({
    x = x, y = y, width = minWidth or 0, height = BUTTON_HEIGHT,
    label = ui.Label({text = text, translate = false}),
    onClick = function() onClick() end,
  })
  self:addChild(button)
  return button
end

-- Lays out the buttons, the scrubber and the action row
function Transport:addControls()
  local x = PADDING
  local y = PADDING
  local buttons = {
    {"|<", function() self:keyAction("home") end},
    {"<<", function() self:keyAction("[") end},
    {"<", function() self:keyAction("left") end},
    {"play", function() self:keyAction("space") end, 56},
    {">", function() self:keyAction("right") end},
    {">>", function() self:keyAction("]") end},
    {">|", function() self:keyAction("end") end},
  }
  for _, spec in ipairs(buttons) do
    local button = self:addButton(spec[1], x, y, spec[2], spec[3] or 30)
    if spec[1] == "play" then
      self.playButton = button
    end
    x = x + button.width + BUTTON_GAP
  end
  self.readoutX = x + PADDING

  self.scrubber = Scrubber({
    transport = self,
    x = PADDING, y = y + BUTTON_HEIGHT + PADDING,
    width = self.width - PADDING * 2, height = SCRUBBER_HEIGHT,
  })
  self:addChild(self.scrubber)

  x = PADDING
  y = self.scrubber.y + SCRUBBER_HEIGHT + PADDING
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
function Transport:totalFrames()
  local timeline = self.timeline
  if not timeline then
    return 0
  end
  local total = timeline:lastFrame()
  for _, track in ipairs(timeline.tracks) do
    total = math.max(total, track.frameCount or 0)
  end
  return total
end

-- The next speed on the ladder in a direction, from wherever the current speed sits
---@param speed number
---@param direction integer 1 faster, -1 slower
---@return number
function Transport.nextSpeed(speed, direction)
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
function Transport:keyAction(key, shift)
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
    timeline:setSpeed(Transport.nextSpeed(timeline.speed, -1))
  elseif key == "]" then
    timeline:setSpeed(Transport.nextSpeed(timeline.speed, 1))
  elseif key == "home" then
    timeline:seek(0)
  elseif key == "end" then
    timeline:seek(timeline:lastFrame())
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
  return self:keyAction(key, shift)
end

---@return string
function Transport:readout()
  local timeline = self.timeline
  if not timeline then
    return "nothing open"
  end
  local total = self:totalFrames()
  local recorded = timeline:lastFrame()
  local text = string.format("frame %d / %d   speed %gx", timeline.frame, total, timeline.speed)
  if recorded < total then
    text = text .. string.format("   recorded to %d", recorded)
  end
  return text
end

---@param dt number
function Transport:updateSelf(dt)
  local text = (self.timeline and not self.timeline.paused) and "pause" or "play"
  self.playButton.label:setText(text, nil, false)
end

function Transport:drawSelf()
  GraphicsUtil.drawRectangle("fill", self.x, self.y, self.width, self.height, 0, 0, 0, 0.6)
  GraphicsUtil.print(self:readout(), self.x + self.readoutX, self.y + PADDING + 4)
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
