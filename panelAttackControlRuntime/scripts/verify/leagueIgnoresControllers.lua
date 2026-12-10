--- Check that a league client stops hearing the controller once it ignores controllers
--- Presses the pad button bound to Swap1 before and after league/Controllers.ignore and fails unless the
--- game saw the first press and not the second. Needs a controller connected and configured.
local inputManager = require("client.src.inputManager")
local Controllers = require("tools.panelAttackControlRuntime.scripts.cpu.league.Controllers")

-- whether the game registered any controller key as down or held during a press of Swap1
local function pressPadAndListen(bot)
  local heard = false
  bot:sendPadDown("Swap1")
  for _ = 1, 3 do
    bot:wait(1)
    for key, state in pairs(inputManager.allKeys.isDown) do
      if string.find(key, ":", 1, true) and state ~= 0 then
        heard = true
      end
    end
    for key, held in pairs(inputManager.allKeys.isPressed) do
      if string.find(key, ":", 1, true) and held ~= 0 then
        heard = true
      end
    end
  end
  bot:sendPadUp("Swap1")
  bot:wait(5)

  return heard
end

return function(bot)
  if not bot:hasPad() then
    bot:fail("no controller is connected")
  end
  local before = pressPadAndListen(bot)
  Controllers.ignore()
  local after = pressPadAndListen(bot)
  bot:log(string.format("pad heard before ignoring: %s, after: %s", tostring(before), tostring(after)))
  if not before or after then
    bot:fail("expected the pad heard before ignoring and not after")
  end
end
