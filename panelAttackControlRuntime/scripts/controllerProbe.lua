--- Report the connected controllers and which controller bindings a command can press
--- A binding naming a raw button index arrives as a button press a command can send; a hat or axis binding is polled from the hardware and
--- cannot be sent. Also times what polling pads costs a frame.
local inputManager = require("client.src.inputManager")
local joystickManager = require("common.lib.joystickManager")
local consts = require("common.engine.consts")

local GAMEPAD_BUTTONS = {"a", "b", "x", "y", "start", "back", "leftshoulder", "rightshoulder", "dpup", "dpdown",
                         "dpleft", "dpright"}

-- A binding looks like "<guid>:<joystick number>:<input>", and only a plain number for the input
-- is something joystickpressed can deliver
---@param binding string
---@return boolean
local function isDrivableByEvent(binding)
  local input = string.match(tostring(binding), "^.*:.*:(.+)$")

  return input ~= nil and tonumber(input) ~= nil
end

return function(bot)
  bot:wait(60)

  local joysticks = love.joystick.getJoysticks()
  bot:log("connected joysticks: " .. #joysticks)
  for i, joystick in ipairs(joysticks) do
    bot:log(string.format("  [%d] %s gamepad=%s hats=%d axes=%d buttons=%d guid=%s", i, joystick:getName(),
                          tostring(joystick:isGamepad()), joystick:getHatCount(), joystick:getAxisCount(),
                          joystick:getButtonCount(), joystick:getGUID()))

    for _, gamepadButton in ipairs(GAMEPAD_BUTTONS) do
      local inputType, inputIndex = joystick:getGamepadMapping(gamepadButton)
      bot:log(string.format("      %-14s %s %s", gamepadButton, tostring(inputType), tostring(inputIndex)))
    end
  end

  -- what the player would actually be driven by, which is the saved configuration and not the
  -- gamepad mapping love reports
  for index, inputConfig in ipairs(inputManager.inputConfigurations) do
    if inputConfig.deviceType == "controller" then
      bot:log(string.format("controller configuration %d:", index))
      for _, keyName in ipairs(consts.KEY_NAMES) do
        local binding = inputConfig[keyName]
        if binding then
          bot:log(string.format("      %-10s %-60s scriptable=%s", keyName, binding,
                                tostring(isDrivableByEvent(binding))))
        end
      end
    end
  end

  bot:log(string.format("assignable devices: %d", #inputManager:getAssignableDevices()))

  -- time the real per frame call rather than a reimplementation of it
  local reps = 2000
  local start = love.timer.getTime()
  for _ = 1, reps do
    inputManager:dPadToButtons()
  end
  local perCall = (love.timer.getTime() - start) / reps * 1000
  bot:log(string.format("dPadToButtons: %.4fms per frame with %d pad(s) connected", perCall, #joysticks))

  -- and what it allocates, because per frame garbage is what turns into collection spikes
  collectgarbage("collect")
  local before = collectgarbage("count")
  for _ = 1, reps do
    inputManager:dPadToButtons()
  end
  local perCallKb = (collectgarbage("count") - before) / reps
  bot:log(string.format("dPadToButtons: %.4fkB allocated per frame, %.1fkB per second at 60fps", perCallKb,
                        perCallKb * 60))

  -- getJoysticks alone, since it allocates a fresh table every frame regardless of hats
  start = love.timer.getTime()
  for _ = 1, reps do
    local _ = love.joystick.getJoysticks()
  end
  bot:log(string.format("love.joystick.getJoysticks: %.4fms per frame", (love.timer.getTime() - start) / reps * 1000))

  -- hats=0 means the costly inner loop never runs here, so price one hat directly: this is what
  -- every frame would additionally cost for a pad that does report a dpad as a hat
  if joysticks[1] then
    local joystick = joysticks[1]
    joystickManager:registerJoystick(joystick)

    start = love.timer.getTime()
    for _ = 1, reps do
      local _ = joystickManager:getJoystickButtonName(joystick, "up1")
    end
    local namePerCall = (love.timer.getTime() - start) / reps * 1000
    bot:log(string.format("getJoystickButtonName: %.5fms per call, and one hat costs four of them", namePerCall))

    collectgarbage("collect")
    before = collectgarbage("count")
    for _ = 1, reps do
      local _ = joystickManager:getJoystickButtonName(joystick, "up1")
    end
    local nameKb = (collectgarbage("count") - before) / reps
    bot:log(string.format("getJoystickButtonName: %.5fkB per call", nameKb))
    bot:log(string.format("so one hat would add about %.4fms and %.4fkB per frame, %.1fkB per second",
                          namePerCall * 4, nameKb * 4, nameKb * 4 * 60))
  end
end
