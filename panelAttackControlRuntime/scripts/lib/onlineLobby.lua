-- Drives Online's lobby with the keys, as a player does: the lobby of tabs (Players, Single Player and Leaderboard) and the
-- older lobby of buttons, which opens a submenu for each player. The lobby of tabs keeps its players and its leaderboard on the
-- tabs themselves; on older checkouts the scene kept them.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local onlineLobby = {}

-- the lobby of tabs' tabs, by their order
onlineLobby.TABS = {players = 1, singlePlayer = 2, leaderboard = 3}

local KEYS = menus.PLAYER_KEYS[1]
-- the most presses it takes to walk the lobby list to a player
local MOST_STEPS = 12

-- Names this player before logging in, as the game's name screen does: the server goes by the config's name, and a room takes the
-- player of the local player's name for this one
---@param name string
function onlineLobby.setPlayerName(name)
  config.name = name
  GAME.localPlayer.name = name
end

-- Returns the lobby scene while a script is in the lobby: the current scene, or the scene owning it when it is a menu the lobby
-- opened, such as a player's challenges
---@return table
function onlineLobby.getScene()
  return gameState.getOwningScene(gameState.getTopScene())
end

-- Whether the lobby is the lobby of tabs
---@return boolean
function onlineLobby.hasTabs()
  return onlineLobby.getScene().playersTab ~= nil
end

-- Whether the older lobby's entry is a player's
---@param entry table?
---@return boolean
local function isPlayerEntry(entry)
  return entry ~= nil and (entry.lobbyType == "player" or (entry.textButton and entry.textButton.lobbyType == "player"))
end

-- Returns the older lobby's highlighted entry
---@return table?
local function getSelectedLobbyEntry()
  local menu = onlineLobby.getScene().lobbyMenu
  local entries = menu.menuItems or menu.children
  return entries and entries[menu.selectedIndex]
end

-- Returns the lobby of tabs' selected row
---@return table?
function onlineLobby.getSelectedRow()
  local rows = menus.getRowsHolder(onlineLobby.getScene())
  return rows.shownRows[rows.menu.selectedIndex]
end

-- Returns the rows of the other players on the lobby of tabs' Players tab
---@return table[]
local function listPlayerRows()
  local scene = onlineLobby.getScene()
  local playerRows = {}
  if scene.playerRows then
    for _, row in pairs(scene.playerRows) do
      playerRows[#playerRows + 1] = row
    end
    return playerRows
  end
  for _, row in ipairs(scene.playersTab.options.rows) do
    -- this player's own row opens nothing, and a room's row has the room's key
    if row.open and row.key:find("^player") then
      playerRows[#playerRows + 1] = row
    end
  end
  return playerRows
end

-- Whether the row is another player's row on the lobby of tabs' Players tab
---@param row table?
---@return boolean
function onlineLobby.isPlayerRow(row)
  for _, playerRow in ipairs(listPlayerRows()) do
    if playerRow == row then
      return true
    end
  end
  return false
end

-- Whether the lobby lists another player
---@return boolean
function onlineLobby.hasListedPlayer()
  local scene = onlineLobby.getScene()
  if onlineLobby.hasTabs() then
    return #listPlayerRows() > 0
  end
  for _, entry in ipairs(scene.lobbyMenu.menuItems or scene.lobbyMenu.children or {}) do
    if isPlayerEntry(entry) then
      return true
    end
  end
  return false
end

-- Returns the index in TABS of the lobby of tabs' picked tab: the one its page shows, or on an older checkout whose lobby holds
-- its menus on a menu screen, the one the screen's first page shows, or the one the screen keeps for the lobby's menu where it
-- shows every menu on itself
---@return integer
function onlineLobby.getPickedTabIndex()
  local scene = onlineLobby.getScene()
  local menuScreen = scene.menuScreen
  if scene.menuRows then
    return scene.menuRows.tabs:getPickedIndex()
  elseif not menuScreen then
    return scene.page.pickedTabIndex
  elseif menuScreen.pages then
    return menuScreen.pages[1].pickedTabIndex
  end
  return menuScreen:getPickedTabIndex(scene.onlineLevel)
end

-- Returns how many tabs the lobby of tabs has
---@return integer
local function countTabs()
  local scene = onlineLobby.getScene()
  if scene.onlineLevel then
    return #scene.onlineLevel.tabs
  end
  if scene.menuRows then
    return #scene.menuRows.tabs.buttonGroup.buttons
  end
  return #scene.page.options.tabs
end

-- Picks the lobby of tabs' tab with the next tab key, failing the run if it never comes up
---@param bot ScriptBot
---@param index integer one of TABS
function onlineLobby.pickTab(bot, index)
  for _ = 1, countTabs() do
    if onlineLobby.getPickedTabIndex() == index then
      return
    end
    bot:tap(KEYS.raise2, 20)
  end
  if onlineLobby.getPickedTabIndex() ~= index then
    bot:fail("the next tab key never picked tab " .. index .. ": " .. bot:summarizeState())
  end
end

-- Moves the presses from the lobby of tabs' tabs down past the picked tab's fixed rows, such as the leaderboard's filters, to its
-- rows, where an older checkout's page always has them
---@param bot ScriptBot
function onlineLobby.moveToRows(bot)
  local rows = menus.getRowsHolder(onlineLobby.getScene())
  if not rows.focusedPart then
    return
  end
  local function isOnRows()
    -- an older checkout's page names the part
    return rows.focusedPart == rows.menu or rows.focusedPart == "rows"
  end
  for _ = 0, #rows.shownFixedRows do
    if isOnRows() then
      return
    end
    bot:tap(KEYS.down, 8)
  end
  if not isOnRows() then
    bot:fail("down from the tabs past " .. #rows.shownFixedRows .. " fixed rows didn't reach the rows")
  end
end

---@class LobbyLeaderboard
---@field lineCount integer how many lines the leaderboard tab lists
---@field firstLine integer the place of the first line the tab has a row for
---@field ownLine integer? the place of this player's line, nil when the tab lists none

-- Returns what the lobby of tabs' Leaderboard tab lists, nil before the server sent the ranked players
---@return LobbyLeaderboard?
function onlineLobby.findLeaderboard()
  local scene = onlineLobby.getScene()
  local tab = scene.leaderboardTab
  local isOnTab = tab.options ~= nil
  local leaderboard = isOnTab and tab.leaderboard or scene.leaderboard
  if not leaderboard then
    return nil
  end
  local lines = isOnTab and tab.lines or leaderboard
  local ownLine
  for place, line in ipairs(lines) do
    if line.is_you or line.player and line.player.isOwn then
      ownLine = place
      break
    end
  end
  return {lineCount = #lines, firstLine = isOnTab and tab.firstLine or scene.leaderboardFirstRank, ownLine = ownLine}
end

-- Returns the leaderboard findLeaderboard finds, for a script that waited for the ranked players
---@return LobbyLeaderboard
function onlineLobby.getLeaderboard()
  return assert(onlineLobby.findLeaderboard(), "the server has not sent the ranked players")
end

-- Takes the ranked players away from the lobby of tabs, so findLeaderboard returns nil until the server sends them again
function onlineLobby.forgetLeaderboard()
  local scene = onlineLobby.getScene()
  if scene.leaderboardTab.options then
    scene.leaderboardTab.leaderboard = nil
  else
    scene.leaderboard = nil
  end
end

-- Highlights the first player the lobby lists, on the Players tab of the lobby of tabs
---@param bot ScriptBot
function onlineLobby.selectPlayer(bot)
  local hasTabs = onlineLobby.hasTabs()
  if hasTabs then
    onlineLobby.pickTab(bot, onlineLobby.TABS.players)
    onlineLobby.moveToRows(bot)
  end
  for _ = 1, MOST_STEPS do
    if hasTabs and onlineLobby.isPlayerRow(onlineLobby.getSelectedRow()) or not hasTabs and isPlayerEntry(getSelectedLobbyEntry()) then
      return
    end
    bot:tap(KEYS.down, 8)
  end
  bot:fail("no player in the lobby list: " .. bot:summarizeState())
end

-- Whether a player's challenges are open: a card over the lobby of tabs, or on older checkouts a menu scene the lobby owns or a
-- level of its menu screen, or a submenu on the older lobby
---@return boolean
function onlineLobby.isPlayerOpen()
  local scene = onlineLobby.getScene()
  if scene.playersTab and scene.playersTab.hasChallengesShowing then
    return scene.playersTab:hasChallengesShowing()
  end
  return (scene.playerSubMenu or scene.playerScene or scene.playerLevel) ~= nil
end

-- Shows the player's challenges on the lobby of tabs without pressing their row
---@param publicId integer
function onlineLobby.showChallenges(publicId)
  local scene = onlineLobby.getScene()
  if scene.playersTab.showChallenges then
    scene.playersTab:showChallenges(publicId)
  elseif scene.openPlayer then
    scene:openPlayer(publicId)
  else
    GAME.navigationStack:push(scene:createPlayerScene(publicId))
  end
end

-- Takes the open player's challenges away from the lobby of tabs
function onlineLobby.closeChallenges()
  local scene = onlineLobby.getScene()
  if scene.playersTab.closeChallenges then
    scene.playersTab:closeChallenges()
  elseif scene.menuScreen then
    scene.menuScreen:back()
  else
    GAME.navigationStack:popTo(scene)
  end
end

-- Opens the first player's challenges
---@param bot ScriptBot
function onlineLobby.openPlayer(bot)
  onlineLobby.selectPlayer(bot)
  bot:tap(KEYS.swap, 30)
  if not onlineLobby.isPlayerOpen() then
    bot:fail("select on a player opened none of their challenges: " .. bot:summarizeState())
  end
end

-- Opens the first player's versus challenge, which challenges them, or accepts their challenge when they sent one
---@param bot ScriptBot
function onlineLobby.chooseVersus(bot)
  onlineLobby.openPlayer(bot)
  local versus = onlineLobby.hasTabs() and loc("menu_versus") or "vs"
  if not bot:selectEntry(versus, {exact = true}) then
    bot:fail("the player's challenges have no " .. versus .. ": " .. bot:summarizeState())
  end
  bot:tap(KEYS.swap, 30)
end

return onlineLobby
