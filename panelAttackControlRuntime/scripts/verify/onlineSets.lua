--- Check that online first-to-five sets unlock their achievement rows as the room's win counts reach five
--- Runs as one of two games in the same local lobby. The host challenges the guest and they play fourteen games, the
--- loser of each holding raise until it tops out. The first set goes to 4-4 and the host wins game 9, then the host
--- wins the next set 5-0. The host checks that game 9 is unlocked only once the first set ends, and that the 5-0 is
--- unlocked only once the second set ends, since the first set's four lost games do not count against the second.
--- With --uneven the host instead wins one set 5-0 on a different level from the guest, and checks it unlocks no set row.
--- Needs a window: without one the keyboard never claims the seat in online character select.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
--- @arg level  the modern level this side plays at, 5 by default
--- @flag uneven  play the one 5-0 set the host must not be credited with, the two sides given different levels
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local inputDrivers = require("tools.panelAttackControlRuntime.scripts.session.inputDrivers")
local Controllers = require("tools.panelAttackControlRuntime.scripts.league.Controllers")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local LevelPresets = require("common.data.LevelPresets")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")

local PARTNER_FRAMES = 60 * 120
local GAMES = 14
-- the games the host loses: the even games of the first set, which take it to 4-4
local HOST_LOSES = {[2] = true, [4] = true, [6] = true, [8] = true}
local GAME_9 = "win-a-game-9-in-a-first-to-five-ft5"
local FIVE_NIL = "win-a-first-to-five-ft5-without-dropping-a-game-win-5-0"
local RATED = "get-a-non-provisional-rank-online"
local AGAINST_A_PLAYER = "win-a-first-to-five-ft5-set-against-a-copper-player"
-- what the host has unlocked after each game: game 9 from the first set's end, the 5-0 from the second's
local EXPECTED = {
  [8] = {[GAME_9] = false, [FIVE_NIL] = false},
  [9] = {[GAME_9] = true, [FIVE_NIL] = false},
  [13] = {[FIVE_NIL] = false},
  [14] = {[FIVE_NIL] = true},
}
local UNEVEN_GAMES = 5
local UNEVEN_EXPECTED = {[5] = {[FIVE_NIL] = false, [GAME_9] = false, [AGAINST_A_PLAYER] = false}}

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

local function isUnlocked(id)
  return GAME.achievements.progress:isUnlocked(id)
end

local function roomWins()
  local wins = {}
  for _, player in ipairs(GAME.battleRoom and GAME.battleRoom.players or {}) do
    wins[#wins + 1] = player.name .. " " .. OnlineRoom.winsOf(player)
  end
  return table.concat(wins, ", ")
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function lobbyEntries()
  local menu = gameState.currentScene().lobbyMenu
  return menu.menuItems or menu.children or {}, menu
end

local function lobbyHasAPlayer(bot)
  return bot:waitForState(function()
    for _, entry in ipairs(lobbyEntries()) do
      if isPlayerEntry(entry) then
        return true
      end
    end
  end, PARTNER_FRAMES)
end

-- Walks to the first player in the lobby and answers vs, which challenges them or accepts their challenge
local function chooseVsOnTheFirstPlayer(bot)
  for _ = 1, 12 do
    local entries, menu = lobbyEntries()
    if isPlayerEntry(entries[menu.selectedIndex]) then
      break
    end
    bot:tap("down", 8)
  end
  bot:tap("return", 30)
  expect(bot, gameState.currentScene().playerSubMenu ~= nil, "select on a player opened the submenu")
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
end

local function openRoom(bot, role)
  if role == "host" then
    expect(bot, lobbyHasAPlayer(bot), "the guest is in the lobby")
  else
    expect(bot, bot:waitForState(function(state)
      return (state.incomingChallenges or 0) > 0
    end, PARTNER_FRAMES * 2), "a challenge arrived")
    bot:waitSeconds(1)
  end
  chooseVsOnTheFirstPlayer(bot)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES), "the room opened")
  -- a press before character select has settled is lost and leaves the seat without a device
  bot:waitSeconds(2)
end

-- Plays one game, holding raise until this side tops out when it is the one to lose
local function playGame(bot, driver, loses)
  OnlineRoom.readyUp(bot, driver)
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inOnlineMatch(bot)
  end, PARTNER_FRAMES), "the match started")
  if loses then
    bot:wait(200)
    driver.hold("Raise1")
  end
  bot:waitForState(function(state)
    return state.matchEnded == true or not OnlineRoom.inOnlineMatch(bot)
  end, menus.TOP_OUT_FRAMES)
  if loses then
    driver.release("Raise1")
  end
  OnlineRoom.leaveResultScreen(bot, driver)
  bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES)
end

local function roomLevels()
  local levels = {}
  for _, player in ipairs(GAME.battleRoom and GAME.battleRoom.players or {}) do
    levels[#levels + 1] = player.name .. " " .. tostring(player.settings.level)
  end
  return table.concat(levels, ", ")
end

local function checkHost(bot, game, expected)
  bot:log(string.format("after game %d: wins %s, levels %s | game 9 %s, 5-0 %s, non-provisional rank %s, rating %s, league %s",
                        game, roomWins(), roomLevels(), tostring(isUnlocked(GAME_9)), tostring(isUnlocked(FIVE_NIL)),
                        tostring(isUnlocked(RATED)), tostring(GAME.localPlayer.rating), tostring(GAME.localPlayer.league)))
  for id, unlocked in pairs(expected[game] or {}) do
    expect(bot, isUnlocked(id) == unlocked, string.format("after game %d %s is %s", game, id,
                                                          unlocked and "unlocked" or "locked"))
  end
end

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name")
  -- the room finds its local player by this name, so a profile that booted with another name gets no seat to claim
  GAME.localPlayer.name = config.name
  local level = tonumber(bot:arg("level", "5"))
  config.level = level
  GAME.localPlayer:setLevelData(LevelPresets.getModern(level))
  GAME.localPlayer:setLevel(level)
  local role = bot:arg("role")
  local uneven = bot:arg("uneven", "false") == "true"
  local games = uneven and UNEVEN_GAMES or GAMES
  local expected = uneven and UNEVEN_EXPECTED or EXPECTED
  OnlineRoom.enterLobby(bot)
  Controllers.ignore()
  local driver = inputDrivers.create(bot, false)
  if role == "host" then
    for _, id in ipairs({GAME_9, FIVE_NIL, AGAINST_A_PLAYER}) do
      expect(bot, not isUnlocked(id), id .. " starts locked")
    end
  end
  openRoom(bot, role)

  for game = 1, games do
    local hostLoses = not uneven and HOST_LOSES[game] == true
    playGame(bot, driver, (role == "host") == hostLoses)
    -- the game result reaches the room a moment after the result screen
    bot:waitSeconds(2)
    if role == "host" then
      checkHost(bot, game, expected)
    end
  end
  if role == "host" then
    bot:shot(uneven and "host-room-after-the-uneven-set" or "host-room-after-both-sets")
  end
  bot:quit()
end
