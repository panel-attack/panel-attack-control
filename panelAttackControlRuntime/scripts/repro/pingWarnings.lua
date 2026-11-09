--- One-off: screenshots of the connection warning (client/src/ui/ConnectionWarning.lua) in the lobby's challenge menu, the
--- room and the match. Two games log in to the same local lobby. The host shoots each place with every connection fine,
--- with its own connection faked slow and with the guest's faked slow. The match should show no warning at all.
--- A touch on the warning's centre has to reach whatever is under it, never the warning, since it takes no taps.
--- The host holds raise after --seconds so the match ends. The guest plays along.
--- Needs a window: without one the keyboard never claims the seat in online character select.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg language  a language code such as JP to play in, the profile's language by default
--- @arg seconds  how long the match runs before the host tops out, 16 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")

local PARTNER_FRAMES = 60 * 120

-- a connection where rollback is likely, faked on the host for the shots that need a slow one
local SLOW_PING = {current = 1500, jitter = 40, average = 1400}

---@type table<PublicPlayerID, PingSummary>
local fakePings = {}

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

-- makes the net client answer from fakePings first, so a local server's fast connections can look slow
local function fakeSlowConnections()
  local realPingOf = GAME.netClient.pingOf
  GAME.netClient.pingOf = function(netClient, publicId)
    return fakePings[publicId] or realPingOf(netClient, publicId)
  end
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

---@return PublicPlayerID?
local function otherPlayerId()
  for publicId in pairs(GAME.netClient.pings or {}) do
    if publicId ~= GAME.localPlayer.publicId then
      return publicId
    end
  end
end

---@param element UiElement
---@param found ConnectionWarning[]
---@return ConnectionWarning[]
local function connectionWarningsIn(element, found)
  if element.TYPE == "ConnectionWarning" then
    found[#found + 1] = element
  end
  for _, child in ipairs(element.children) do
    connectionWarningsIn(child, found)
  end
  return found
end

-- checks a touch on the centre of every connection warning's area goes past it, through the scene's own touch lookup
local function touchEveryWarning(bot)
  local root = gameState.currentScene().uiRoot
  for _, warning in ipairs(connectionWarningsIn(root, {})) do
    local x, y = warning:getScreenPos()
    x, y = x + warning.width / 2, y + warning.height / 2
    local touched = root:getTouchedElement(x, y)
    bot:log(string.format("touch at %d,%d reached %s; warning shown %s, card at %d,%d %dx%d",
      x, y, tostring(touched and touched.TYPE), tostring(warning.icon.isVisible), x - warning.width / 2,
      y - warning.height / 2, warning.width, warning.height))
    if touched == warning or touched == warning.icon then
      bot:fail("a touch on a warning reached the warning, which takes no taps")
    end
  end
end

local function shoot(bot, name)
  bot:wait(3)
  bot:log("shot " .. name .. ": " .. tostring(bot:shot(name)))
end

-- shoots the scene fine, with our connection slow and with the other's slow, then leaves it fine
local function shootScene(bot, place, otherId)
  fakePings = {}
  shoot(bot, place .. "-fine")
  fakePings[GAME.localPlayer.publicId] = SLOW_PING
  shoot(bot, place .. "-own-slow")
  fakePings = {[otherId] = SLOW_PING}
  shoot(bot, place .. "-other-slow")
  touchEveryWarning(bot)
  fakePings = {}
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

local function openRoom(bot, role, otherId)
  if role == "guest" then
    expect(bot, bot:waitForState(function(state)
      return (state.incomingChallenges or 0) > 0
    end, PARTNER_FRAMES * 2), "a challenge arrived")
    bot:waitSeconds(1)
  end
  selectFirstPlayer(bot)
  bot:tap("return", 30)
  if role == "host" then
    shootScene(bot, "challenge", otherId)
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
  local seconds = tonumber(bot:arg("seconds", "16"))
  local language = bot:arg("language")
  if language then
    GAME:setLanguage(language)
  end
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  fakeSlowConnections()

  expect(bot, bot:waitForState(function()
    return GAME.netClient:pingOf(GAME.localPlayer.publicId) ~= nil and otherPlayerId() ~= nil
  end, PARTNER_FRAMES), "the lobby has our own ping and the other player")
  local otherId = otherPlayerId()
  bot:waitSeconds(4)

  openRoom(bot, role, otherId)
  if role == "host" then
    -- ready first so the device prompt is gone, while the guest waits before readying
    OnlineRoom.readyUp(bot, driver)
    bot:waitSeconds(1)
    shootScene(bot, "room", otherId)
  else
    bot:waitSeconds(20)
    OnlineRoom.readyUp(bot, driver)
  end
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
  bot:waitSeconds(6)
  if role == "host" then
    shootScene(bot, "match", otherId)
    expect(bot, #connectionWarningsIn(gameState.currentScene().uiRoot, {}) == 0, "the match has no connection warning")
  end
  bot:waitSeconds(math.max(1, seconds - 10))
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
