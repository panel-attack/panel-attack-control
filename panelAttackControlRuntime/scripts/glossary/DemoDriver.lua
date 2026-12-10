-- Plays a glossary demo's steps on a controller, one frame's input at a time.
--
-- A demo is written as the swaps it makes - where, and for a frame trick on which frame - rather
-- than as the frame by frame inputs a puzzle file stores, because nobody can read or edit the
-- second. The driver works out the walk to each swap from where the cursor actually is, so a board
-- that rises or a cursor that starts somewhere else still makes the swaps the demo asks for.
local class = require("common.lib.class")
local KeyDataEncoding = require("common.data.KeyDataEncoding")

-- A step is a swap, which the driver walks the cursor to, or a press of buttons exactly as given -
-- for what a swap cannot say, like a direction held down or a swap pressed while moving.
---@class DemoStep
---@field row integer? a swap's row, counted from the bottom as the cursor counts it
---@field column integer? a swap's left panel
---@field press string[]? buttons held down together: up, down, left, right, swap, raise
---@field frames integer? how many frames a press is held, 1 by default
---@field frame integer? the frame the step starts on; as soon as it can if absent
---@field input string? a press's input character, which the driver works out from its buttons

-- An even pace a viewer can follow; a frame trick that needs faster hands sets its own, 1 at the fastest
local DEFAULT_PACE = 10

-- each button's bit in a controller input, as KeyDataEncoding decodes them
local BUTTON_BITS = {raise = 32, swap = 16, up = 8, down = 4, left = 2, right = 1}

---The one input character with every button of a press down.
---@param buttons string[]
---@return string
local function pressInput(buttons)
  local bits = 0
  for _, button in ipairs(buttons) do
    bits = bits + assert(BUTTON_BITS[button], "a press of " .. tostring(button) .. ", which is not a button")
  end
  return KeyDataEncoding.base64encode[bits + 1]
end

---@class DemoDriver
---@field steps DemoStep[]
---@field next integer the step being carried out
---@field held integer how many frames the current press has been held
---@field previous string the input given last frame
---@field problems string[] every step made on a later frame than the demo asked for
---@field pace integer the fewest frames from one move, swap or press to the next move or swap; a press itself is never held
--- up by it, so a timed trick like a stealth keeps its frames
---@field lastPress integer? the frame of the last move or swap, or the last frame of the last press
---@field heldByPace boolean? whether the pace kept the current swap waiting past its frame
---@overload fun(steps: DemoStep[], pace: integer?): DemoDriver
local DemoDriver = class(
  ---@param self DemoDriver
  ---@param steps DemoStep[]
  ---@param pace integer? the fewest frames from one move, swap or press to the next move or swap, DEFAULT_PACE if not given
  function(self, steps, pace)
    self.steps = steps
    self.pace = pace or DEFAULT_PACE
    for _, step in ipairs(steps) do
      if step.press then
        step.input = pressInput(step.press)
      end
    end
    self.next = 1
    self.held = 0
    self.previous = KeyDataEncoding.idle
    self.problems = {}
  end
)

---@return boolean
function DemoDriver:isDone()
  return self.next > #self.steps
end

---This frame's input for a press step.
---@param stack {clock: integer}
---@param step DemoStep
---@return string
function DemoDriver:pressStep(stack, step)
  if self.held == 0 and step.frame and stack.clock < step.frame then
    return KeyDataEncoding.idle
  end
  self.held = self.held + 1
  if self.held >= (step.frames or 1) then
    self.held = 0
    self.next = self.next + 1
    self.lastPress = stack.clock
  end
  return step.input
end

---The direction that takes the cursor a cell closer to the swap, or nil when it is on it.
---@param stack {cur_row: integer, cur_col: integer}
---@param swap DemoStep
---@return string?
local function stepToward(stack, swap)
  if stack.cur_row < swap.row then
    return KeyDataEncoding.up
  elseif stack.cur_row > swap.row then
    return KeyDataEncoding.down
  elseif stack.cur_col < swap.column then
    return KeyDataEncoding.right
  elseif stack.cur_col > swap.column then
    return KeyDataEncoding.left
  end
end

---This frame's input.
---@param stack {clock: integer, cur_row: integer, cur_col: integer}
---@return string
function DemoDriver:getInput(stack)
  local input = KeyDataEncoding.idle
  local swap = self.steps[self.next]
  local rested = not self.lastPress or stack.clock - self.lastPress >= self.pace
  if swap and swap.press then
    input = self:pressStep(stack, swap)
  elseif swap and not rested then
    if swap.frame and stack.clock >= swap.frame and not stepToward(stack, swap) then
      self.heldByPace = true
    end
  elseif swap then
    local step = stepToward(stack, swap)
    if step then
      -- a direction held on the frame before only moves again once the repeat delay runs out
      if self.previous == KeyDataEncoding.idle then
        input = step
      end
    elseif self.previous ~= KeyDataEncoding.swap and (swap.frame == nil or stack.clock >= swap.frame) then
      if swap.frame and stack.clock > swap.frame and self.heldByPace then
        self.problems[#self.problems + 1] = string.format(
          "swap %d at row %d column %d asked for frame %d but the pace of %d frames held it until frame %d",
          self.next, swap.row, swap.column, swap.frame, self.pace, stack.clock)
      elseif swap.frame and stack.clock > swap.frame then
        self.problems[#self.problems + 1] = string.format(
          "swap %d at row %d column %d asked for frame %d but the cursor got there on frame %d",
          self.next, swap.row, swap.column, swap.frame, stack.clock)
      end
      self.heldByPace = nil
      input = KeyDataEncoding.swap
      self.next = self.next + 1
    end
    if input ~= KeyDataEncoding.idle then
      self.lastPress = stack.clock
    end
  end

  self.previous = input
  return input
end

DemoDriver.DEFAULT_PACE = DEFAULT_PACE

return DemoDriver
