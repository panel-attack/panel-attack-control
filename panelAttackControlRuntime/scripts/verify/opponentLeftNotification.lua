--- Check that an opponent leaving an online room is told in a notification, without a message screen in the way
--- Runs as one of two games in the same local lobby. The host challenges the guest and the room opens. The
--- guest then leaves the room the way losing its connection does. The host must be back in the lobby at once,
--- with no transition playing, and show a notification naming the guest that leaves on its own.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg guestName  the guest's name, which the host's notification must give
--- @arg during  select (the default) to leave from character select, or match to ready both sides up and have the guest
---   log out mid-match the way quitting the game does
--- @arg out  an absolute directory to film the host into, a PNG a frame with frames.tsv beside them holding each
---   frame's caption and game time. The match is filmed on the real clock, since holding the host's clock would
---   leave it far enough behind for the guest to abort for latency; from the room closing the clock is held to
---   the film's, one 60th of a second a frame, so the notification is filmed smoothly
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local holdClockToFilm = require("tools.panelAttackControlRuntime.scripts.verify.filmClock")

-- how long either side waits for the other to arrive or answer
local PARTNER_FRAMES = 60 * 120
-- how long the guest stays in the room before leaving
local STAY_SECONDS = 6
-- how long the guest plays before logging out, long enough for the host to be filmed playing first
local PLAY_SECONDS = 14
-- how far into its match the host starts filming, past the countdown
local FILM_FROM_MATCH_FRAME = 200
local TAIL_FRAMES = 40
-- each shot leaves an 8 MB image the collector cannot see the size of
local GARBAGE_FRAMES = 10

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

-- Films the host into out from when start is called until stop is, captioned, holding the clock from holdClock on
---@param bot ScriptBot
---@param out string?
---@return table film with caption, start(), holdClock() and stop(); doing nothing without out
local function filmInto(bot, out)
  local film = {recording = false, frame = 0, caption = ""}
  if not out then
    function film.start() end
    function film.holdClock() end
    function film.stop() end
    return film
  end
  os.execute("mkdir -p '" .. out .. "'")
  local tsv = io.open(out .. "/frames.tsv", "w")
  function film.start()
    film.recording = true
  end
  function film.holdClock()
    film.releaseClock = holdClockToFilm()
  end
  function film.stop()
    film.recording = false
    if film.releaseClock then
      film.releaseClock()
    end
    tsv:close()
    bot:log("filmed " .. film.frame .. " frames into " .. out)
  end
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    bot:shot(string.format("%s/%05d.png", out, film.frame))
    tsv:write(film.frame, "\t", film.caption, "\t", string.format("%.4f", love.timer.getTime()), "\n")
    if film.frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)
  return film
end

-- Readies this side up and waits for the match to start
---@param bot ScriptBot
---@param driver table
local function playMatch(bot, driver)
  OnlineRoom.readyUp(bot, driver)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
end

local function lobby()
  return gameState.currentScene()
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function selectedLobbyEntry()
  local menu = lobby().lobbyMenu
  local entries = menu.menuItems or menu.children
  return entries and entries[menu.selectedIndex]
end

local function openSubmenu(bot)
  for _ = 1, 12 do
    if isPlayerEntry(selectedLobbyEntry()) then
      break
    end
    bot:tap("down", 8)
  end
  bot:tap("return", 30)
  expect(bot, lobby().playerSubMenu ~= nil, "select on a player opened the submenu")
end

local function notificationTexts()
  local texts = {}
  for _, notification in ipairs(GAME.notificationCenter.notifications) do
    texts[#texts + 1] = notification.label.text
  end
  return texts
end

local function host(bot, driver)
  bot:waitForState(function()
    for _, entry in ipairs(lobby().lobbyMenu.menuItems or lobby().lobbyMenu.children or {}) do
      if isPlayerEntry(entry) then
        return true
      end
    end
  end, PARTNER_FRAMES)
  openSubmenu(bot)
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES), "the guest accepted and the room opened")
  bot:shot("host-room")
  local film = filmInto(bot, bot:arg("out"))
  if driver then
    playMatch(bot, driver)
    bot:waitForState(function(state)
      return (state.matchClock or 0) >= FILM_FROM_MATCH_FRAME
    end, PARTNER_FRAMES)
    film.caption = "Online match against " .. bot:arg("guestName", "guest") .. ", who is about to leave"
  else
    film.caption = "Host in character select; the guest is about to leave"
  end
  film.start()

  local leftOnFrame
  expect(bot, bot:waitForState(function()
    if not leftOnFrame and GAME.battleRoom == nil then
      leftOnFrame = bot:frame()
      film.holdClock()
      film.caption = bot:arg("guestName", "guest") .. (driver and " quit" or " left")
        .. ": straight back to the lobby with a notification, instead of the old 5 second message screen"
    end
    return bot:scene() == "Lobby" and not GAME.navigationStack.transition
  end, PARTNER_FRAMES), "the host is back in the lobby after the guest left")
  local backOnFrame = bot:frame()
  bot:log("room closed on frame " .. tostring(leftOnFrame) .. ", lobby on screen with no transition on frame " .. backOnFrame)
  expect(bot, backOnFrame - (leftOnFrame or backOnFrame) <= 30, "the lobby came up within half a second of the room closing")

  local texts = notificationTexts()
  bot:log("notifications: " .. table.concat(texts, " | "))
  local guestName = bot:arg("guestName", "guest")
  -- the server's reason: "<name> left", or "<name> logged out" when the guest quit
  expect(bot, #texts == 1 and texts[1]:sub(1, #guestName + 1) == guestName .. " ", "one notification names the guest and why the room closed")
  bot:wait(30)
  bot:shot("host-lobby-notification")

  expect(bot, bot:waitForState(function()
    return #GAME.notificationCenter.notifications == 0
  end, 60 * 6), "the notification left on its own")
  bot:wait(TAIL_FRAMES)
  film.stop()
  bot:shot("host-lobby-notification-gone")
end

local function guest(bot, driver)
  expect(bot, bot:waitForState(function(state)
    return (state.incomingChallenges or 0) > 0
  end, PARTNER_FRAMES * 2), "a challenge arrived")
  bot:waitSeconds(1)
  openSubmenu(bot)
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, 600), "accepting opened the room")
  if driver then
    playMatch(bot, driver)
    bot:waitSeconds(PLAY_SECONDS)
    -- logging out leaves the room without the client abort that abandoning it sends, as a player quitting does
    bot:log("the guest logs out mid-match")
    GAME.netClient:logout()
  else
    bot:waitSeconds(STAY_SECONDS)
    OnlineRoom.abandonRoom(bot, "the guest leaves the room")
  end
  bot:waitSeconds(2)
end

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name")
  OnlineRoom.enterLobby(bot)
  local driver
  if bot:arg("during", "select") == "match" then
    Controllers.ignore()
    driver = inputDrivers.create(bot, false)
  end
  if bot:arg("role") == "host" then
    host(bot, driver)
  else
    guest(bot, driver)
  end
  bot:log(bot:stateSummary())
  bot:quit()
end
