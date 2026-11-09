--- One-off: logs every key the game believes is held, once a second, without pressing anything itself
--- @arg seconds  how long to watch (default 15)
local inputManager = require("client.src.inputManager")

local function heldKeys()
  local held = {}
  for key, duration in pairs(inputManager.allKeys.isPressed) do
    if duration and duration ~= 0 then
      held[#held + 1] = string.format("%s=%.1fs", key, duration)
    end
  end
  for key, state in pairs(inputManager.allKeys.isDown) do
    if state and state ~= 0 then
      held[#held + 1] = key .. "(down)"
    end
  end
  table.sort(held)
  return table.concat(held, " ")
end

return function(bot)
  local seconds = tonumber(bot:arg("seconds", "15"))
  for second = 1, seconds do
    bot:waitSeconds(1)
    bot:log(string.format("t=%ds focused=%s held: %s", second, tostring(GAME.focused), heldKeys()))
  end
  bot:quit()
end
