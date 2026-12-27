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
local logBackIn = OnlineRoom.logBackIn
local loggedInAgain = false
OnlineRoom.logBackIn = function()
  loggedInAgain = true
  return true
end
OnlineRoom.returnToLobby(menuBot)
OnlineRoom.logBackIn = logBackIn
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
OnlineRoom.logBackIn = function()
  loggedInAgain = true
  return true
end
OnlineRoom.returnToLobby(strayBot)
OnlineRoom.logBackIn = logBackIn
assert(strayBot.escapes == 1, "escape stops once it reaches the main menu: " .. strayBot.escapes)
assert(loggedInAgain, "a client backed out to the main menu logs in to the lobby again")

-- Logs a dropped client back in against a server giving one answer per login: "down" for one that can't be reached, or
-- what the login finished with. Returns whether it got in, how many logins it took and why the client gave up.
---@param answers ("down"|table)[]
---@param isAskedToStop fun(logins: integer): boolean
---@return boolean? loggedIn
---@return integer logins
---@return string? failure
local function logBackInAgainst(answers, isAskedToStop)
  local logins = 0
  local failure
  local listeners = {}
  -- the message about the lost connection is still on screen, and a lobby opened over it would be lost with it
  local stack = {transition = {}}
  local retryBot = {getArg = function() end, log = function() end, waitSeconds = function() end, fail = function(_, reason)
    failure = reason
  end}
  function retryBot:waitForState(predicate)
    if predicate({}) then
      return true
    end
    stack.transition = nil
    return predicate({})
  end
  local netClient = {connectSignal = function(_, _, subscriber, callback)
    listeners[subscriber] = callback
  end, disconnectSignal = function(_, _, subscriber)
    listeners[subscriber] = nil
  end}
  local openLobbyOn, savedStack, savedClient = OnlineRoom.openLobbyOn, GAME.navigationStack, GAME.netClient
  OnlineRoom.openLobbyOn = function()
    assert(not stack.transition, "the lobby is opened once the message is gone")
    logins = logins + 1
    local answer = answers[logins]
    if answer == "down" then
      answer = {loggedIn = false, message = loc("ss_could_not_connect")}
    end
    for subscriber, callback in pairs(listeners) do
      callback(subscriber, answer)
    end
    if not answer.loggedIn then
      stack.transition = {}
    end
  end
  GAME.navigationStack, GAME.netClient = stack, netClient
  local ok, loggedIn = pcall(OnlineRoom.logBackIn, retryBot, function()
    return isAskedToStop(logins)
  end)
  OnlineRoom.openLobbyOn, GAME.navigationStack, GAME.netClient = openLobbyOn, savedStack, savedClient
  assert(ok, loggedIn)
  assert(next(listeners) == nil, "no login leaves its listener behind")
  return loggedIn, logins, failure
end

local function neverStop()
  return false
end

-- A restarting server refuses connections for a while, and the client keeps trying until it answers
local loggedIn, logins, failure = logBackInAgainst({"down", "down", "down", "down", {loggedIn = true}}, neverStop)
assert(loggedIn and logins == 5 and not failure, "logs in once the server is back: " .. logins .. " " .. tostring(failure))

-- A client the server turns away would be turned away again, so it says why and ends
loggedIn, logins, failure = logBackInAgainst({"down", {loggedIn = false, message = "Error message\nbanned"}}, neverStop)
assert(not loggedIn and logins == 2 and failure == "denied: banned", "a refusal ends the client: " .. tostring(failure))

-- The league asking its hosts to leave is heard while the server is down
loggedIn, logins, failure = logBackInAgainst({"down", "down", "down"}, function(tried)
  return tried == 2
end)
assert(not loggedIn and logins == 2 and not failure, "stops trying once asked to leave: " .. logins)

-- On the lobby of tabs a player's challenges are a card over the lobby with none of the older submenu's entries
local challengeOverlay = {isClosed = false}
local lobby = {playersTab = {challengeOverlay = challengeOverlay, showChallenges = function() end}}
function lobby.playersTab:closeChallenges()
  challengeOverlay.isClosed = true
end
local navigationStack = GAME.navigationStack
GAME.navigationStack = {scenes = {lobby}, getActiveScene = function()
  return lobby
end}
local closed, closeFailure = pcall(OnlineRoom.closePlayerSubmenu, {wait = function() end})
GAME.navigationStack = navigationStack
assert(closed, closeFailure)
assert(challengeOverlay.isClosed, "a player's challenges left open over the lobby are closed")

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
