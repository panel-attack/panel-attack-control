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

-- Newer checkouts' character select takes Swap1 alone as select, where older ones took Start as well
local readyState = {scene = "CharacterSelect2pScene", overlayActive = false, hasDevice = true, cursorElement = "readyButton",
                    wantsReady = false}
local readyBot = {log = bot.log, summarizeState = bot.summarizeState}
function readyBot:repeatUntil(action, predicate, attempts)
  for _ = 1, attempts do
    if predicate(readyState) then
      return true
    end
    action()
  end
  return predicate(readyState)
end
OnlineRoom.pressReady(readyBot, {press = function(keyName)
  readyState.wantsReady = readyState.wantsReady or keyName == "Swap1"
end})
assert(readyState.wantsReady, "the ready button is pressed with the select every checkout takes")

-- A client logged out of the server lands on the main menu, where escape quits the game. So from
-- there it logs in again rather than backing out any further.
local menuBot = {escapes = 0}
function menuBot:getSceneName()
  return "MainMenuScene"
end
function menuBot:press()
  self.escapes = self.escapes + 1
end
function menuBot:getBackKey()
  return "escape"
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
function strayBot:getBackKey()
  return "escape"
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

-- On the lobby of tabs a player's challenges are a card over the lobby with none of the older submenu's entries
local isCardShowing = true
local lobby = {playersTab = {}}
function lobby.playersTab:hasChallengesShowing()
  return isCardShowing
end
function lobby.playersTab:closeChallenges()
  isCardShowing = false
end
local navigationStack = GAME.navigationStack
GAME.navigationStack = {scenes = {lobby}, getActiveScene = function()
  return lobby
end}
local closed, closeFailure = pcall(OnlineRoom.closePlayerSubmenu, {wait = function() end})
GAME.navigationStack = navigationStack
assert(closed, closeFailure)
assert(not isCardShowing, "a player's challenges left open over the lobby are closed")

-- Runs the action with a navigation stack and a room that both fail, and returns what it logged
---@param action fun(bot: table)
---@return string
local function captureFailureLog(action)
  local messages = {}
  local failingBot = {getSceneName = function()
    return "EndlessMenuScene"
  end, getBackKey = function()
    return "escape"
  end, summarizeState = function()
    return ""
  end, log = function(_, message)
    messages[#messages + 1] = message
  end, press = function() end, waitSeconds = function() end}
  local stack, room = GAME.navigationStack, GAME.battleRoom
  GAME.navigationStack = {popToLowest = function()
    error("the stack has no lobby")
  end}
  ---@type any
  local failingRoom = {shutdown = function()
    error("the room would not shut down")
  end}
  GAME.battleRoom = failingRoom
  local ok, failure = pcall(action, failingBot)
  GAME.navigationStack, GAME.battleRoom = stack, room
  assert(ok, failure)
  return table.concat(messages, "\n")
end

-- A client that can't get back to the lobby goes on, but says why, as it is otherwise stuck without a trace
local roomFailure = captureFailureLog(function(failingBot)
  OnlineRoom.abandonRoom(failingBot, "a test")
end)
assert(roomFailure:find("the room would not shut down", 1, true), "abandoning a room logs its failure: " .. roomFailure)
local lobbyFailure = captureFailureLog(OnlineRoom.returnToLobby)
assert(lobbyFailure:find("the stack has no lobby", 1, true), "returning to the lobby logs its failure: " .. lobbyFailure)
