local KeyDataEncoding = require("common.data.KeyDataEncoding")

-- Turns the per frame input the engine consumes into the key events the real client consumes.
--
-- The two arenas used to disagree about how a CPU presses things. Headless returned one encoded
-- input per engine frame and fed it straight to the stack; the visible client ran a multi frame
-- turn that pressed keys through the input driver, and each frozen version carried its own copy of
-- the cadence constants that decided how long to hold each one. Two implementations of the same
-- policy, one of them duplicated fourteen times into files that can never be edited again - and
-- when they drifted apart over a twenty frame delayed auto shift, every headless measurement was of
-- a different game than the one deciding the title.
--
-- So there is one input now, and this is the only thing that differs between the arenas: headless
-- hands the encoded value to the engine, and online it becomes key edges. An encoded input is a
-- picture of what is held on that frame, while a key event is a change to that picture, so the work
-- here is entirely about emitting each change exactly once.
local InputTranslator = {}
InputTranslator.__index = InputTranslator

-- Which action each bit of an encoded input stands for. KeyDataEncoding stores the value as six
-- booleans from the high bit down, so this is indexed the same way rather than by bit value.
local ACTION_AT = {"Raise1", "Swap1", "Up", "Down", "Left", "Right"}

---@return InputTranslator
function InputTranslator.new()
  ---@class InputTranslator
  ---@field held table<string, boolean> the actions whose keys are currently down
  local translator = {held = {}}

  return setmetatable(translator, InputTranslator)
end

---The actions an encoded input says are held on its frame.
---@param encoded string one character of KeyDataEncoding
---@return table<string, boolean>
function InputTranslator.actionsFor(encoded)
  local bits = KeyDataEncoding.base64decode[encoded]
  -- Refusing to guess. An input the encoding does not define is a bug upstream, and treating it as
  -- an idle frame would hide it as a CPU that mysteriously stopped playing.
  assert(bits, "not an encoded input: " .. tostring(encoded))

  local actions = {}
  for index, action in ipairs(ACTION_AT) do
    if bits[index] then
      actions[action] = true
    end
  end

  return actions
end

---Advances to the next frame's input and reports what changed.
---@param encoded string
---@return string[] pressed actions whose key goes down this frame
---@return string[] released actions whose key comes up this frame
function InputTranslator:step(encoded)
  local wanted = InputTranslator.actionsFor(encoded)
  local pressed, released = {}, {}

  for action in pairs(wanted) do
    if not self.held[action] then
      pressed[#pressed + 1] = action
    end
  end
  for action in pairs(self.held) do
    if not wanted[action] then
      released[#released + 1] = action
    end
  end

  self.held = wanted

  return pressed, released
end

---Lets go of everything still held.
---
---A run that ends between a press and its release leaves the key down, and the client carries that
---into whatever it does next - a direction stuck on through the result screen and into the next
---match's character select.
---@return string[] released
function InputTranslator:release()
  local released = {}
  for action in pairs(self.held) do
    released[#released + 1] = action
  end
  self.held = {}

  return released
end

return InputTranslator
