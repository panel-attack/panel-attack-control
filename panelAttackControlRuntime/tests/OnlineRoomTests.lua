local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")

---A bot whose game sits on one scene, counting what readyUp presses.
---@param scene string
local function botOn(scene)
  local bot = {presses = 0}
  function bot:repeatUntil(action, predicate, attempts)
    for _ = 1, attempts or 10 do
      if predicate({scene = scene, overlayActive = false, hasDevice = false, cursorElement = "leaveButton",
                    wantsReady = false}) then
        return true
      end
      action()
    end
    return false
  end
  function bot:log() end
  function bot:stateSummary()
    return ""
  end
  local driver = {press = function()
    bot.presses = bot.presses + 1
  end}
  return bot, driver
end

-- Readying up presses Start and Up until the room says it is ready. A challenger who leaves meanwhile
-- closes the room back to the lobby, where the same presses open the first menu entry, Endless, and
-- put the client in a room of its own that the lobby never hears it leave. So readying stops pressing
-- the moment character select is gone.
local bot, driver = botOn("Lobby")
OnlineRoom.readyUp(bot, driver)
assert(bot.presses == 0, "nothing is pressed once the room has closed: " .. bot.presses)

bot, driver = botOn("CharacterSelect2p")
OnlineRoom.readyUp(bot, driver)
assert(bot.presses > 0, "in character select it presses until the room is ready")
