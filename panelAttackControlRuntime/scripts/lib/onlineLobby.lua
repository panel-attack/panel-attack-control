-- Drives Online's lobby with the keys, as a player does: the lobby of tabs (Players, Single Player and Leaderboard) and the
-- older lobby of buttons, which opens a submenu for each player.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local onlineLobby = {}

-- the lobby of tabs' tabs, by their order
onlineLobby.TABS = {players = 1, singlePlayer = 2, leaderboard = 3}

local KEYS = menus.PLAYER_KEYS[1]
-- the most presses it takes to walk the lobby list to a player
local MOST_STEPS = 12

-- Returns the lobby scene while a script is in the lobby: the current scene, or the scene owning it when it is a menu the lobby
-- opened, such as a player's challenges
---@return table
function onlineLobby.getScene()
  local scene = gameState.getTopScene()
  return scene.getOwner and scene:getOwner() or scene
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
  local page = menus.getShownPage(onlineLobby.getScene())
  return page.shownRows[page.menu.selectedIndex]
end

-- Whether the row is a player's row on the lobby of tabs' Players tab
---@param row table?
---@return boolean
function onlineLobby.isPlayerRow(row)
  for _, playerRow in pairs(onlineLobby.getScene().playerRows) do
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
    return next(scene.playerRows) ~= nil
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
  if not menuScreen then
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

-- Highlights the first player the lobby lists, on the Players tab of the lobby of tabs
---@param bot ScriptBot
function onlineLobby.selectPlayer(bot)
  local hasTabs = onlineLobby.hasTabs()
  if hasTabs then
    onlineLobby.pickTab(bot, onlineLobby.TABS.players)
  end
  for _ = 1, MOST_STEPS do
    if hasTabs and onlineLobby.isPlayerRow(onlineLobby.getSelectedRow()) or not hasTabs and isPlayerEntry(getSelectedLobbyEntry()) then
      return
    end
    bot:tap(KEYS.down, 8)
  end
  bot:fail("no player in the lobby list: " .. bot:summarizeState())
end

-- Opens the first player's challenges: a menu of them on the lobby of tabs, a submenu on the older lobby
---@param bot ScriptBot
function onlineLobby.openPlayer(bot)
  onlineLobby.selectPlayer(bot)
  bot:tap(KEYS.swap, 30)
  local scene = onlineLobby.getScene()
  local opened = scene.playerSubMenu ~= nil
  if onlineLobby.hasTabs() then
    -- the challenges are a menu scene the lobby owns, or on an older checkout a level of its menu screen
    opened = scene.playerScene ~= nil or scene.playerLevel ~= nil
  end
  if not opened then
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
