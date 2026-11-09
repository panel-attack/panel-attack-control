--- One-off: the connection warning (client/src/ui/ConnectionWarning.lua) against a player whose connection really is
--- slow. The guest turns on the client's laggy network mode (TcpClient:activateDelayedProcessing), which holds every
--- message it receives for 3 seconds, so it answers each server ping 3 seconds late and the server measures that.
--- The host waits for the guest's measured ping, then shoots the challenge menu, the room and the match, and holds
--- the room for --hold seconds so it can be watched live.
--- Needs a window: without one the keyboard never claims the seat in online character select.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg hold  seconds the host stays in the room before readying, 30 by default
--- @arg seconds  how long the match runs before the host tops out, 20 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")

local PARTNER_FRAMES = 60 * 180

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

---@return PublicPlayerID?
local function otherPlayerId()
  for publicId in pairs(GAME.netClient.pings or {}) do
    if publicId ~= GAME.localPlayer.publicId then
      return publicId
    end
  end
end

local function logPings(bot)
  for publicId, ping in pairs(GAME.netClient.pings or {}) do
    bot:log(string.format("ping of %d: %d ms now, %d ms average, %d ms jitter", publicId, ping.current, ping.average,
      ping.jitter))
  end
end

local function shoot(bot, name)
  bot:wait(3)
  logPings(bot)
  bot:log("shot " .. name .. ": " .. tostring(bot:shot(name)))
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function selectFirstPlayer(bot)
  for _ = 1, 12 do
    local menu = gameState.currentScene().lobbyMenu
    local entries = menu.menuItems or menu.children or {}
    if isPlayerEntry(entries[menu.selectedIndex]) then
      return
    end
    bot:tap("down", 8)
  end
end

local function openRoom(bot, role)
  if role == "guest" then
    expect(bot, bot:waitForState(function(state)
      return (state.incomingChallenges or 0) > 0
    end, PARTNER_FRAMES), "a challenge arrived")
    bot:waitSeconds(1)
  end
  selectFirstPlayer(bot)
  bot:tap("return", 30)
  if role == "host" then
    shoot(bot, "challenge-lagging-guest")
  end
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES), "the room opened")
  bot:waitSeconds(2)
end

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name")
  GAME.localPlayer.name = config.name
  local role = bot:arg("role")
  local hold = tonumber(bot:arg("hold", "30"))
  local seconds = tonumber(bot:arg("seconds", "20"))
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)

  if role == "guest" then
    local tcpClient = GAME.netClient.tcpClient
    tcpClient:activateDelayedProcessing()
    -- the game never calls updateNetwork, which releases the delayed messages, so drive it on every network read
    local processIncomingMessages = tcpClient.processIncomingMessages
    tcpClient.processIncomingMessages = function(client)
      local connected = processIncomingMessages(client)
      client:updateNetwork(love.timer.getDelta())
      return connected
    end
    bot:log("ok: every message from the server now arrives 3 seconds late")
  else
    expect(bot, bot:waitForState(function()
      local other = otherPlayerId()
      local ping = other and GAME.netClient:pingOf(other)
      return ping ~= nil and ping.average > 1000
    end, PARTNER_FRAMES), "the guest's measured ping is over a second")
    logPings(bot)
  end

  openRoom(bot, role)
  if role == "host" then
    OnlineRoom.readyUp(bot, driver)
    shoot(bot, "room-lagging-guest")
    bot:log("holding the room for " .. hold .. " seconds")
    bot:waitSeconds(hold)
  else
    bot:waitSeconds(hold + 5)
    OnlineRoom.readyUp(bot, driver)
  end
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
  bot:waitSeconds(8)
  if role == "host" then
    shoot(bot, "match-lagging-guest")
  end
  bot:waitSeconds(math.max(1, seconds - 8))
  if role == "host" then
    driver.hold("Raise1")
  end
  bot:waitForState(function(state)
    return state.matchEnded == true or not OnlineRoom.inOnlineMatch(bot)
  end, menus.TOP_OUT_FRAMES)
  if role == "host" then
    driver.release("Raise1")
  end
  bot:waitSeconds(2)
  bot:quit()
end
