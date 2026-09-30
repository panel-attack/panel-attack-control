--- Drive the online lobby's leaderboard, a player's submenu and an online room's ranked selector
--- Runs as one of two games in the same local lobby. The guest waits for a vs challenge and accepts it.
--- The host shows the leaderboard and leaves it with escape and with select, opens the guest's submenu
--- and backs out of it, then challenges the guest and in the room toggles its ranked selector. After
--- each step it checks where input goes: the leaderboard or submenu while focused, the lobby list after.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
local InputSource = require("client.src.input.InputSource")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

local KEYS = menus.PLAYER_KEYS[1]
-- how long either side waits for the other to arrive or answer
local PARTNER_FRAMES = 60 * 120

local function lobby()
  return gameState.currentScene()
end

local function selectedLobbyEntry()
  local menu = lobby().lobbyMenu
  local entries = menu.menuItems or menu.children
  return entries and entries[menu.selectedIndex]
end

local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

local function selectPlayerEntry(bot)
  for _ = 1, 12 do
    if isPlayerEntry(selectedLobbyEntry()) then
      return
    end
    bot:tap("down", 8)
  end
  bot:fail("no player entry in the lobby list: " .. bot:stateSummary())
end

local function expect(bot, condition, message)
  if not condition then
    bot:fail(message .. ": " .. bot:stateSummary())
  end
  bot:log("ok: " .. message)
end

-- arrow keys scroll the board while it has focus and the lobby list after it lets go
local function checkLeaderboard(bot, closeKey)
  local scene = lobby()
  bot:selectEntry("lb_show_board")
  bot:tap("return", 30)
  bot:waitForState(function()
    return scene.leaderboard.data ~= nil
  end, 180)
  expect(bot, scene.leaderboard.isVisible, "the leaderboard is shown")
  expect(bot, scene.leaderboard:hasFocus(InputSource.anyPlayer), "the leaderboard has focus")
  local selectedBefore = scene.lobbyMenu.selectedIndex
  bot:tap("down", 8)
  expect(bot, scene.lobbyMenu.selectedIndex == selectedBefore, "down went to the leaderboard, not the lobby list")
  bot:shot("leaderboard-" .. closeKey)

  bot:tap(closeKey, 30)
  expect(bot, bot:scene() == "Lobby", closeKey .. " on the leaderboard stayed in the lobby")
  expect(bot, not scene.leaderboard.isVisible, closeKey .. " hid the leaderboard")
  expect(bot, not scene.leaderboard:hasFocus(), closeKey .. " released the leaderboard's focus")
  expect(bot, scene.leaderboardToggleLabel.text == "lb_show_board", "the toggle reads show again")
  bot:tap("down", 8)
  expect(bot, scene.lobbyMenu.selectedIndex ~= selectedBefore, "down moves the lobby list again")
end

local function openSubmenu(bot)
  selectPlayerEntry(bot)
  bot:tap("return", 30)
  expect(bot, lobby().playerSubMenu ~= nil, "select on a player opened the submenu")
  expect(bot, lobby().playerSubMenu:hasFocus(InputSource.anyPlayer), "the submenu has focus")
end

local function checkSubmenuBack(bot)
  local scene = lobby()
  openSubmenu(bot)
  bot:shot("submenu-open")
  local listIndex = scene.lobbyMenu.selectedIndex
  bot:selectEntry("back", {exact = true})
  expect(bot, scene.lobbyMenu.selectedIndex == listIndex, "down moved the submenu, not the lobby list")
  bot:tap("return", 30)
  expect(bot, scene.playerSubMenu == nil, "back closed the submenu")
  expect(bot, scene.lobbyMenu.focusedChild[InputSource.anyPlayer] == nil, "the lobby list has its focus back")
  bot:tap("down", 8)
  expect(bot, scene.lobbyMenu.selectedIndex ~= listIndex, "down moves the lobby list again")
end

local function moveToRankedSelection(bot)
  for _, key in ipairs({"up", "left", "right", "down"}) do
    for _ = 1, 6 do
      if bot:state().cursorElement == "rankedSelection" then
        return
      end
      bot:tap(key, 8)
    end
  end
  bot:fail("the cursor never reached rankedSelection: " .. bot:stateSummary())
end

local function checkRankedSelector(bot)
  menus.claimDevices(bot, {KEYS.swap})
  local room = GAME.battleRoom
  local localPlayer = GAME.localPlayer
  local remotePlayer
  for _, player in ipairs(room.players) do
    if player ~= localPlayer then
      remotePlayer = player
    end
  end
  local remoteBefore = remotePlayer.settings.wantsRanked
  local before = localPlayer.settings.wantsRanked
  moveToRankedSelection(bot)
  bot:tap(KEYS.swap, 10)
  bot:tap(before and "left" or "right", 10)
  bot:shot("ranked-selector-open")
  bot:tap(KEYS.swap, 10)
  bot:log("wantsRanked " .. tostring(before) .. " -> " .. tostring(localPlayer.settings.wantsRanked))
  expect(bot, localPlayer.settings.wantsRanked == not before, "the ranked selector changed this player's setting")
  expect(bot, remotePlayer.settings.wantsRanked == remoteBefore, "the opponent's setting is untouched")
  bot:tap("left", 8)
  expect(bot, bot:state().cursorElement ~= "rankedSelection", "the cursor left the ranked selector")
  bot:shot("ranked-after")
end

local function host(bot)
  bot:waitForState(function()
    for _, entry in ipairs(lobby().lobbyMenu.menuItems or lobby().lobbyMenu.children or {}) do
      if isPlayerEntry(entry) then
        return true
      end
    end
  end, PARTNER_FRAMES)
  checkLeaderboard(bot, "escape")
  checkLeaderboard(bot, "return")
  checkSubmenuBack(bot)

  openSubmenu(bot)
  bot:selectEntry("vs", {exact = true})
  bot:tap("return", 30)
  expect(bot, bot:waitForState(function(state)
    return OnlineRoom.inCharacterSelect(bot) or (state.outgoingChallenges or 0) > 0
  end, 300), "the vs challenge went out")
  expect(bot, bot:waitForState(function()
    return OnlineRoom.inCharacterSelect(bot)
  end, PARTNER_FRAMES), "the guest accepted and the room opened")
  bot:waitSeconds(2)
  checkRankedSelector(bot)
end

local function guest(bot)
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
  menus.claimDevices(bot, {KEYS.swap})
  -- stay in the room while the host works its ranked selector
  bot:waitSeconds(40)
  bot:shot("guest-room")
end

return function(bot)
  menus.toMainMenu(bot)
  config.name = bot:arg("name")
  OnlineRoom.enterLobby(bot)
  if bot:arg("role") == "host" then
    host(bot)
  else
    guest(bot)
  end
  bot:log(bot:stateSummary())
  bot:quit()
end
