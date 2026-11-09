--- One-off: two games in the same local lobby show each other's ping. Each logs in, waits until the lobby shows the
--- other player's bars and its own ms, then the host challenges the guest and they play one match in which each sees
--- its own ms and the opponent's bars. The host holds raise after --seconds so the match ends, and both log the
--- averagePing of each player from the game result. Fails when no ping update or lobby bars arrive.
--- Needs a window: without one the keyboard never claims the seat in online character select.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg seconds  how long the match runs before the host tops out, 12 by default
--- @arg out  an absolute directory to film into, a PNG every --every frames with frames.tsv beside them
--- @arg every  how many frames apart the film's shots are, 6 by default
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local ServerMessages = require("client.src.network.ServerMessages")
local film = require("tools.panelAttackControlRuntime.scripts.repro.filmEvery")

local PARTNER_FRAMES = 60 * 120

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function lobbyEntries()
  local menu = gameState.currentScene().lobbyMenu
  return menu.menuItems or menu.children or {}, menu
end

-- what the client knows about pings right now, for the log and the film's captions
local function pingSummary()
  local pings = GAME.netClient.pings
  local parts = {}
  if pings then
    parts[#parts + 1] = string.format("own %s ms ±%s", tostring(pings.current), tostring(pings.jitter))
    for publicId, bars in pairs(pings.bars) do
      parts[#parts + 1] = string.format("room player %d: %d bars", publicId, bars)
    end
  else
    parts[#parts + 1] = "no ping update yet"
  end
  for publicId, player in pairs(GAME.netClient.lobbyDataV2.players) do
    parts[#parts + 1] = string.format("lobby %s: %s bars", player.name, tostring(player.ping))
  end
  return table.concat(parts, " | ")
end

local function otherPlayerHasLobbyBars()
  for publicId, player in pairs(GAME.netClient.lobbyDataV2.players) do
    if publicId ~= GAME.localPlayer.publicId and player.ping then
      return true
    end
  end
  return false
end

-- logs the averagePing of every player in each game result as it arrives
local function logGameResults(bot)
  local sanitizeRoomMessage = ServerMessages.sanitizeRoomMessage
  ServerMessages.sanitizeRoomMessage = function(message)
    if message.type == "gameResult" then
      for i, player in ipairs(message.content) do
        bot:log(string.format("game result: player %d (publicId %s) averagePing %s ms", i, tostring(player.publicId),
          tostring(player.averagePing)))
      end
    end
    return sanitizeRoomMessage(message)
  end
end

local function chooseVsOnTheFirstPlayer(bot)
  for _ = 1, 12 do
    local entries, menu = lobbyEntries()
    if isPlayerEntry(entries[menu.selectedIndex]) then
      break
    end
    bot:tap("down", 8)
  end
  bot:tap("return", 30)
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
end

local function openRoom(bot, role)
  if role == "guest" then
    expect(bot, bot:waitForState(function(state)
      return (state.incomingChallenges or 0) > 0
    end, PARTNER_FRAMES * 2), "a challenge arrived")
    bot:waitSeconds(1)
  end
  chooseVsOnTheFirstPlayer(bot)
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
  local seconds = tonumber(bot:arg("seconds", "12"))
  logGameResults(bot)
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  local stopFilm = film(bot, bot:arg("out"), tonumber(bot:arg("every", "6")), pingSummary)

  expect(bot, bot:waitForState(function()
    return GAME.netClient.pings ~= nil and GAME.netClient.pings.current ~= nil and otherPlayerHasLobbyBars()
  end, PARTNER_FRAMES), "the lobby shows our own ping and the other player's bars")
  bot:log("lobby: " .. pingSummary())
  bot:waitSeconds(4)
  bot:shot("lobby")

  openRoom(bot, role)
  OnlineRoom.readyUp(bot, driver)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
  bot:waitSeconds(5)
  bot:log("match: " .. pingSummary())
  bot:shot("match")
  bot:waitSeconds(seconds - 5)
  if role == "host" then
    driver.hold("Raise1")
  end
  bot:waitForState(function(state)
    return state.matchEnded == true or not OnlineRoom.inOnlineMatch(bot)
  end, menus.TOP_OUT_FRAMES)
  if role == "host" then
    driver.release("Raise1")
  end
  bot:waitSeconds(3)
  stopFilm()
  bot:log("after the match: " .. pingSummary())
  bot:quit()
end
