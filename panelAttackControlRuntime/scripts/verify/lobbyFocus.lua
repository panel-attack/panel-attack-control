--- Drive the online lobby's leaderboard, a player's challenges and an online room's ranked selector
--- Runs as one of two games in the same local lobby. The guest waits for a vs challenge and accepts it.
--- The host shows the leaderboard and leaves it, opens the guest's challenges and backs out of them, then challenges the guest
--- and in the room flips its ranked toggle. After each step it checks where input goes. On the lobby of tabs the leaderboard is
--- a tab, picked and left with the tab keys, and a player's challenges a card over it; on the older lobby the leaderboard is a
--- board shown over the lobby list and left with escape and with select, and a player's challenges a submenu.
--- The server needs two ranked players for the leaderboard to move through.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
local InputSource = require("client.src.input.InputSource")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.cpu.league.OnlineRoom")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local onlineLobby = require("tools.panelAttackControlRuntime.scripts.lib.onlineLobby")
local checks = require("tools.panelAttackControlRuntime.scripts.lib.checks")

local KEYS = menus.PLAYER_KEYS[1]
-- how long either side waits for the other to arrive or answer
local PARTNER_FRAMES = 60 * 120

-- On the older lobby arrow keys scroll the board while it has focus and the lobby list after it lets go
local function checkLeaderboard(bot, closeKey)
  local scene = gameState.getTopScene()
  bot:selectEntry("lb_show_board")
  bot:tapSelect(30)
  bot:waitForState(function()
    return scene.leaderboard.data ~= nil
  end, 180)
  checks.expect(bot, scene.leaderboard.isVisible, "the leaderboard is shown")
  checks.expect(bot, scene.leaderboard:hasFocus(InputSource.anyPlayer), "the leaderboard has focus")
  local selectedBefore = scene.lobbyMenu.selectedIndex
  bot:tap("down", 8)
  checks.expect(bot, scene.lobbyMenu.selectedIndex == selectedBefore, "down went to the leaderboard, not the lobby list")
  bot:takeShot("leaderboard-" .. closeKey)

  bot:tap(closeKey, 30)
  checks.expect(bot, bot:getSceneName() == "LobbyScene", closeKey .. " on the leaderboard stayed in the lobby")
  checks.expect(bot, not scene.leaderboard.isVisible, closeKey .. " hid the leaderboard")
  checks.expect(bot, not scene.leaderboard:hasFocus(InputSource.anyPlayer), closeKey .. " released the leaderboard's focus")
  checks.expect(bot, scene.leaderboardToggleLabel.text == "lb_show_board", "the toggle reads show again")
  bot:tap("down", 8)
  checks.expect(bot, scene.lobbyMenu.selectedIndex ~= selectedBefore, "down moves the lobby list again")
end

-- On the older lobby back closes a player's submenu and gives the lobby list its focus back
local function checkSubmenuBack(bot)
  local scene = gameState.getTopScene()
  onlineLobby.openPlayer(bot)
  local focusingSources = scene.playerSubMenu.focusedFrom or scene.playerSubMenu.focusedBy
  checks.expect(bot, focusingSources[InputSource.anyPlayer] ~= nil, "the submenu has focus")
  bot:takeShot("submenu-open")
  local listIndex = scene.lobbyMenu.selectedIndex
  bot:selectEntry("back", {exact = true})
  checks.expect(bot, scene.lobbyMenu.selectedIndex == listIndex, "down moved the submenu, not the lobby list")
  bot:tapSelect(30)
  checks.expect(bot, scene.playerSubMenu == nil, "back closed the submenu")
  -- a list that keeps its selected item focused has its focus back on one of its own items
  local focused = scene.lobbyMenu.focusedChild[InputSource.anyPlayer]
  checks.expect(bot, focused == nil or focused.parent == scene.lobbyMenu, "the lobby list has its focus back")
  bot:tap("down", 8)
  checks.expect(bot, scene.lobbyMenu.selectedIndex ~= listIndex, "down moves the lobby list again")
end

-- Returns the index of the selected row of the menu shown: the lobby of tabs' or the open player's challenges
---@return integer
local function getSelectedIndex()
  return menus.getShownRows(gameState.getTopScene()).selectedIndex
end

-- On the lobby of tabs the next tab key picks the leaderboard, whose lines take down, and the previous tab key goes back to
-- Players, on the row it was on
---@param bot ScriptBot
local function checkLeaderboardTab(bot)
  local playersIndex = getSelectedIndex()
  onlineLobby.pickTab(bot, onlineLobby.TABS.leaderboard)
  checks.expect(bot, bot:waitForState(function()
    return onlineLobby.findLeaderboard() ~= nil
  end, 180), "the leaderboard tab has the ranked players")
  onlineLobby.moveToRows(bot)
  local lineIndex = getSelectedIndex()
  bot:tap(KEYS.down, 8)
  checks.expect(bot, getSelectedIndex() == lineIndex + 1, "down moved to the next line of the leaderboard")
  bot:takeShot("leaderboard-tab")

  for _ = 1, 2 do
    bot:tap(KEYS.raise, 20)
  end
  checks.expect(bot, onlineLobby.getPickedTabIndex() == onlineLobby.TABS.players, "the previous tab key went back to Players")
  checks.expect(bot, bot:getSceneName() == "LobbyScene", "the tab keys stayed in the lobby")
  checks.expect(bot, getSelectedIndex() == playersIndex, "Players is on the row it was on")
end

-- On the lobby of tabs escape leaves a player's challenges for Players, back on the player
---@param bot ScriptBot
local function checkChallengesBack(bot)
  onlineLobby.openPlayer(bot)
  bot:takeShot("challenges-open")
  bot:tap(KEYS.down, 8)
  checks.expect(bot, getSelectedIndex() == 2, "down moved to the player's second challenge")
  bot:tap("escape", 30)
  checks.expect(bot, not onlineLobby.isPlayerOpen(), "escape left the player's challenges")
  checks.expect(bot, onlineLobby.getPickedTabIndex() == onlineLobby.TABS.players, "the lobby is on Players")
  checks.expect(bot, onlineLobby.isPlayerRow(onlineLobby.getSelectedRow()), "Players is still on the player")
end

local function moveToRankedSelection(bot)
  for _, key in ipairs({"up", "left", "right", "down"}) do
    for _ = 1, 6 do
      if bot:getState().cursorElement == "rankedSelection" then
        return
      end
      bot:tap(key, 8)
    end
  end
  bot:fail("the cursor never reached rankedSelection: " .. bot:summarizeState())
end

-- Flips the local player's ranked toggle the cursor is on: one select on newer checkouts, while on older ones select only gives the
-- toggle the presses, left and right set it and another select lets go of it
---@param bot ScriptBot
local function flipRankedToggle(bot)
  local settings = GAME.localPlayer.settings
  local before = settings.wantsRanked
  bot:tap(KEYS.swap, 10)
  if settings.wantsRanked == before then
    bot:tap(before and "left" or "right", 8)
    bot:tap(KEYS.swap, 10)
  end
end

local function checkRankedSelector(bot)
  menus.claimDevices(bot, {KEYS.swap})
  local room = gameState.getBattleRoom()
  local localPlayer = GAME.localPlayer
  local remotePlayer
  for _, player in ipairs(room.players) do
    if player ~= localPlayer then
      remotePlayer = player
    end
  end
  assert(remotePlayer, "no opponent is in the room")
  local remoteBefore = remotePlayer.settings.wantsRanked
  local before = localPlayer.settings.wantsRanked
  moveToRankedSelection(bot)
  bot:takeShot("ranked-toggle")
  flipRankedToggle(bot)
  bot:log("wantsRanked " .. tostring(before) .. " -> " .. tostring(localPlayer.settings.wantsRanked))
  checks.expect(bot, localPlayer.settings.wantsRanked == not before, "the ranked toggle changed this player's setting")
  checks.expect(bot, remotePlayer.settings.wantsRanked == remoteBefore, "the opponent's setting is untouched")
  bot:tap("left", 8)
  checks.expect(bot, bot:getState().cursorElement ~= "rankedSelection", "the cursor left the ranked toggle")
  bot:takeShot("ranked-after")
end

local function playAsHost(bot)
  bot:waitForState(onlineLobby.hasListedPlayer, PARTNER_FRAMES)
  if onlineLobby.hasTabs() then
    checkLeaderboardTab(bot)
    checkChallengesBack(bot)
  else
    checkLeaderboard(bot, "escape")
    checkLeaderboard(bot, "z")
    checkSubmenuBack(bot)
  end
  onlineLobby.chooseVersus(bot)
  checks.expect(bot, bot:waitForState(function(state)
    return OnlineRoom.isInCharacterSelect(bot) or (state.outgoingChallenges or 0) > 0
  end, 300), "the vs challenge went out")
  checks.expect(bot, bot:waitForState(function()
    return OnlineRoom.isInCharacterSelect(bot)
  end, PARTNER_FRAMES), "the guest accepted and the room opened")
  bot:waitSeconds(2)
  checkRankedSelector(bot)
end

local function playAsGuest(bot)
  checks.expect(bot, bot:waitForState(function(state)
    return (state.incomingChallenges or 0) > 0
  end, PARTNER_FRAMES * 2), "a challenge arrived")
  bot:waitSeconds(1)
  onlineLobby.chooseVersus(bot)
  checks.expect(bot, bot:waitForState(function()
    return OnlineRoom.isInCharacterSelect(bot)
  end, 600), "accepting opened the room")
  menus.claimDevices(bot, {KEYS.swap})
  -- stay in the room while the host works its ranked selector
  bot:waitSeconds(40)
  bot:takeShot("guest-room")
end

return function(bot)
  menus.waitForMainMenu(bot)
  onlineLobby.setPlayerName(bot:getArg("name"))
  OnlineRoom.enterLobby(bot)
  if bot:getArg("role") == "host" then
    playAsHost(bot)
  else
    playAsGuest(bot)
  end
  bot:log(bot:summarizeState())
  bot:quit()
end
