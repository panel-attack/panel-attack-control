--- Drive the online lobby's leaderboard, a player's submenu and an online room's ranked selector
--- Runs as one of two games in the same local lobby. The guest waits for a vs challenge and accepts it.
--- The host shows the leaderboard and leaves it with escape and with select, opens the guest's submenu
--- and backs out of it, then challenges the guest and in the room flips its ranked toggle. After
--- each step it checks where input goes: the leaderboard or submenu while focused, the lobby list after. On a lobby built as
--- a menu screen the submenu is the pane of the player's challenges in Players, entered and left in place.
--- @required role  host or guest
--- @required name  the name to log in with, different for the two games
--- @arg server  localhost to play on a local server instead of the public one
local InputSource = require("client.src.input.InputSource")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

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
  bot:tap("z", 30)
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
  expect(bot, not scene.leaderboard:hasFocus(InputSource.anyPlayer), closeKey .. " released the leaderboard's focus")
  expect(bot, scene.leaderboardToggleLabel.text == "lb_show_board", "the toggle reads show again")
  bot:tap("down", 8)
  expect(bot, scene.lobbyMenu.selectedIndex ~= selectedBefore, "down moves the lobby list again")
end

local function openSubmenu(bot)
  selectPlayerEntry(bot)
  bot:tap("z", 30)
  expect(bot, lobby().playerSubMenu ~= nil, "select on a player opened the submenu")
  expect(bot, lobby().playerSubMenu.focusedFrom[InputSource.anyPlayer] ~= nil, "the submenu has focus")
end

local function checkSubmenuBack(bot)
  local scene = lobby()
  openSubmenu(bot)
  bot:shot("submenu-open")
  local listIndex = scene.lobbyMenu.selectedIndex
  bot:selectEntry("back", {exact = true})
  expect(bot, scene.lobbyMenu.selectedIndex == listIndex, "down moved the submenu, not the lobby list")
  bot:tap("z", 30)
  expect(bot, scene.playerSubMenu == nil, "back closed the submenu")
  -- a list that keeps its selected item focused has its focus back on one of its own items
  local focused = scene.lobbyMenu.focusedChild[InputSource.anyPlayer]
  expect(bot, focused == nil or focused.parent == scene.lobbyMenu, "the lobby list has its focus back")
  bot:tap("down", 8)
  expect(bot, scene.lobbyMenu.selectedIndex ~= listIndex, "down moves the lobby list again")
end

-- The lobby's menu screen, nil on the older lobby of buttons
---@return MenuScreen?
local function lobbyMenuScreen()
  return lobby().menuScreen
end

-- The index of the lobby menu screen's selected row in its list, which a focused leaderboard or pane leaves alone
---@return integer
local function listIndex()
  return lobbyMenuScreen().listWithPreview.menu.selectedIndex
end

-- Highlights the lobby menu screen's row reading the localized key's text and selects it
---@param bot ScriptBot
---@param key string
local function chooseLobbyRow(bot, key)
  if not bot:selectEntry(loc(key), {exact = true}) then
    bot:fail("no " .. key .. " row in the lobby, highlighted: " .. tostring(bot:selectedText()))
  end
  bot:tap("z", 30)
end

-- Whether the Players menu lists another player
---@return boolean
local function listsPlayer()
  for _, row in ipairs(lobby().playersLevel.rows) do
    if row.player then
      return true
    end
  end
  return false
end

-- Opens Players from the lobby's first menu and highlights the first player in it
---@param bot ScriptBot
local function selectPlayerRow(bot)
  if lobbyMenuScreen():getCurrentLevel() ~= lobby().playersLevel then
    chooseLobbyRow(bot, "lb_players")
  end
  for _ = 1, 12 do
    local row = lobby():selectedRow()
    if row and row.player then
      return
    end
    bot:tap("down", 8)
  end
  bot:fail("no player row in Players: " .. bot:stateSummary())
end

-- Enters the highlighted player's pane of challenges
---@param bot ScriptBot
local function enterPlayerPane(bot)
  selectPlayerRow(bot)
  bot:tap("z", 30)
  local active = lobbyMenuScreen():getActiveLevel()
  expect(bot, active ~= nil and active.publicId ~= nil, "select on a player entered their challenges")
end

-- Arrow keys scroll the board while it has focus and the lobby's first menu after it lets go
---@param bot ScriptBot
---@param closeKey string
local function checkMenuScreenLeaderboard(bot, closeKey)
  local scene = lobby()
  chooseLobbyRow(bot, "lb_leaderboard")
  bot:waitForState(function()
    return scene.leaderboard.data ~= nil
  end, 180)
  expect(bot, scene.leaderboard:hasFocus(InputSource.anyPlayer), "the leaderboard has focus")
  local selectedBefore = listIndex()
  bot:tap("down", 8)
  expect(bot, listIndex() == selectedBefore, "down went to the leaderboard, not the lobby's menu")
  bot:shot("leaderboard-" .. closeKey)

  bot:tap(closeKey, 30)
  expect(bot, bot:scene() == "Lobby", closeKey .. " on the leaderboard stayed in the lobby")
  expect(bot, not scene.leaderboard:hasFocus(InputSource.anyPlayer), closeKey .. " released the leaderboard's focus")
  bot:tap("down", 8)
  expect(bot, listIndex() ~= selectedBefore, "down moves the lobby's menu again")
end

-- Enters a player's challenges and leaves them with escape, back on the player in Players
---@param bot ScriptBot
local function checkPaneBack(bot)
  enterPlayerPane(bot)
  bot:shot("submenu-open")
  local index = listIndex()
  bot:tap("down", 8)
  expect(bot, listIndex() == index, "down moved the challenges, not Players")
  bot:tap("escape", 30)
  expect(bot, lobbyMenuScreen():getActiveLevel() == lobby().playersLevel, "escape left the challenges for Players")
  expect(bot, lobby():selectedRow().player ~= nil, "Players is still on the player")
end

-- Challenges or accepts the player's vs challenge from their pane
---@param bot ScriptBot
local function chooseVsChallenge(bot)
  enterPlayerPane(bot)
  chooseLobbyRow(bot, "vs")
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
  bot:shot("ranked-toggle")
  bot:tap(KEYS.swap, 10)
  bot:log("wantsRanked " .. tostring(before) .. " -> " .. tostring(localPlayer.settings.wantsRanked))
  expect(bot, localPlayer.settings.wantsRanked == not before, "the ranked toggle changed this player's setting")
  expect(bot, remotePlayer.settings.wantsRanked == remoteBefore, "the opponent's setting is untouched")
  bot:tap("left", 8)
  expect(bot, bot:state().cursorElement ~= "rankedSelection", "the cursor left the ranked toggle")
  bot:shot("ranked-after")
end

local function host(bot)
  if lobbyMenuScreen() then
    bot:waitForState(listsPlayer, PARTNER_FRAMES)
    checkMenuScreenLeaderboard(bot, "escape")
    checkMenuScreenLeaderboard(bot, "z")
    checkPaneBack(bot)
    chooseVsChallenge(bot)
    expect(bot, bot:waitForState(function()
      return OnlineRoom.inCharacterSelect(bot)
    end, PARTNER_FRAMES), "the guest accepted and the room opened")
    bot:waitSeconds(2)
    checkRankedSelector(bot)
    return
  end
  bot:waitForState(function()
    for _, entry in ipairs(lobby().lobbyMenu.menuItems or lobby().lobbyMenu.children or {}) do
      if isPlayerEntry(entry) then
        return true
      end
    end
  end, PARTNER_FRAMES)
  checkLeaderboard(bot, "escape")
  checkLeaderboard(bot, "z")
  checkSubmenuBack(bot)

  openSubmenu(bot)
  bot:selectEntry("vs", {exact = true})
  bot:tap("z", 30)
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
  if lobbyMenuScreen() then
    chooseVsChallenge(bot)
  else
    openSubmenu(bot)
    bot:selectEntry("vs", {exact = true})
    bot:tap("z", 30)
  end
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
  -- an online room finds this client's player by name
  GAME.localPlayer.name = config.name
  OnlineRoom.enterLobby(bot)
  if bot:arg("role") == "host" then
    host(bot)
  else
    guest(bot)
  end
  bot:log(bot:stateSummary())
  bot:quit()
end
