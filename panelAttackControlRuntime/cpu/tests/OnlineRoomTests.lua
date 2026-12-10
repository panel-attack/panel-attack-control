local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")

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
  function bot:summarizeState()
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
local bot, driver = botOn("LobbyScene")
OnlineRoom.pressReady(bot, driver)
assert(bot.presses == 0, "nothing is pressed once the room has closed: " .. bot.presses)

bot, driver = botOn("CharacterSelect2pScene")
OnlineRoom.pressReady(bot, driver)
assert(bot.presses > 0, "in character select it presses until the room is ready")

-- A client logged out of the server lands on the main menu, where escape quits the game. So from
-- there it logs in again rather than backing out any further.
local menuBot = {escapes = 0}
function menuBot:getSceneName()
  return "MainMenuScene"
end
function menuBot:press()
  self.escapes = self.escapes + 1
end
function menuBot:waitSeconds() end
function menuBot:log() end
local enterLobby = OnlineRoom.enterLobby
local loggedInAgain = false
OnlineRoom.enterLobby = function()
  loggedInAgain = true
end
OnlineRoom.returnToLobby(menuBot)
OnlineRoom.enterLobby = enterLobby
assert(menuBot.escapes == 0, "escape is never pressed on the main menu: " .. menuBot.escapes)
assert(loggedInAgain, "a client on the main menu logs in to the lobby again")

-- Backing out of a stray menu can itself land on the main menu, and the next escape would quit
local strayBot = {escapes = 0, current = "OptionsMenuScene"}
function strayBot:getSceneName()
  return self.current
end
function strayBot:press()
  self.escapes = self.escapes + 1
  self.current = "MainMenuScene"
end
function strayBot:waitSeconds() end
function strayBot:log() end
loggedInAgain = false
OnlineRoom.enterLobby = function()
  loggedInAgain = true
end
OnlineRoom.returnToLobby(strayBot)
OnlineRoom.enterLobby = enterLobby
assert(strayBot.escapes == 1, "escape stops once it reaches the main menu: " .. strayBot.escapes)
assert(loggedInAgain, "a client backed out to the main menu logs in to the lobby again")
