local consts = require("common.engine.consts")

-- Finds controller bindings that can no longer fire on the pad they name, and works out what they
-- would have to be to fire again.
-- A saved binding is "<guid>:<joystick number>:<input>", where the input is either a raw button
-- index, a hat direction such as up1, or an axis direction such as +y3. The three arrive by
-- completely different routes: buttons come in as joystickpressed events, hats are polled once a
-- frame by inputManager:dPadToButtons and axes come in as joystickaxis events. So a hat binding on
-- a pad that reports no hats is not merely awkward, it is dead - nothing the player presses can
-- ever produce it - and a configuration saved for an older pad keeps looking perfectly valid while
-- half of it does nothing.
---@class PadRepair
local PadRepair = {}

-- Which love gamepad button each action is rebuilt from, the same choice autoConfigureJoystick
-- makes so a repaired configuration matches a freshly configured one
local GAMEPAD_BUTTONS = {
  Up = "dpup",
  Down = "dpdown",
  Left = "dpleft",
  Right = "dpright",
  Swap1 = "a",
  Swap2 = "b",
  TauntUp = "y",
  TauntDown = "x",
  Raise1 = "leftshoulder",
  Raise2 = "rightshoulder",
  Start = "start",
}

-- Splits a saved binding into the pad it names and the input on that pad
---@param binding string?
---@return string? guid
---@return string? input
function PadRepair.parseBinding(binding)
  if type(binding) ~= "string" then
    return nil, nil
  end

  return string.match(binding, "^([^:]+):[^:]*:(.+)$")
end
local parseBinding = PadRepair.parseBinding

-- Whether the pad this binding names can still produce it
---@param binding string
---@param joystick love.Joystick
---@return boolean
function PadRepair.isDeadBinding(binding, joystick)
  local guid, input = parseBinding(binding)
  if not guid or not input or guid ~= joystick:getGUID() then
    return false
  end

  local buttonIndex = tonumber(input)
  if buttonIndex then
    return buttonIndex > joystick:getButtonCount()
  end

  local hatDirection, hatIndex = string.match(input, "^(%a+)(%d+)$")
  if hatDirection == "up" or hatDirection == "down" or hatDirection == "left" or hatDirection == "right" then
    return tonumber(hatIndex) > joystick:getHatCount()
  end

  local axisPair = string.match(input, "^[%+%-][xy](%d+)$")
  if axisPair then
    return tonumber(axisPair) * 2 > joystick:getAxisCount()
  end

  return false
end

-- Builds the binding a freshly configured pad would have for an action, nil when the pad's gamepad
-- mapping has nothing to offer for it
---@param joystick love.Joystick
---@param customId integer|string the per guid joystick number the bindings are keyed on
---@param keyName string one of consts.KEY_NAMES
---@return string?
function PadRepair.buildBinding(joystick, customId, keyName)
  local gamepadButton = GAMEPAD_BUTTONS[keyName]
  if not gamepadButton then
    return nil
  end

  local inputType, inputIndex = joystick:getGamepadMapping(gamepadButton)
  if inputType == "button" then
    return string.format("%s:%s:%s", joystick:getGUID(), customId, inputIndex)
  elseif inputType == "hat" then
    return string.format("%s:%s:%s%s", joystick:getGUID(), customId, gamepadButton, inputIndex)
  end

  return nil
end

---@class PadBindingChange
---@field keyName string the action whose binding is dead
---@field oldBinding string what it is bound to now
---@field newBinding string? what it would have to be, nil when the pad offers no replacement

-- Lists every binding of the configuration that the pad can no longer produce
---@param config table anything keyed by consts.KEY_NAMES, an InputConfiguration in practice
---@param joystick love.Joystick
---@param customId integer|string
---@return PadBindingChange[]
function PadRepair.plan(config, joystick, customId)
  local changes = {}

  for _, keyName in ipairs(consts.KEY_NAMES) do
    local binding = config[keyName]
    if binding and PadRepair.isDeadBinding(binding, joystick) then
      changes[#changes + 1] = {
        keyName = keyName,
        oldBinding = binding,
        newBinding = PadRepair.buildBinding(joystick, customId, keyName),
      }
    end
  end

  return changes
end

-- One line naming every change, for a scripted run whose only output is its log
---@param changes PadBindingChange[]
---@return string
function PadRepair.describe(changes)
  if #changes == 0 then
    return "every binding is alive"
  end

  local parts = {}
  for i, change in ipairs(changes) do
    parts[i] = string.format("%s %s -> %s", change.keyName, change.oldBinding, change.newBinding or "no replacement")
  end

  return table.concat(parts, ", ")
end

return PadRepair
