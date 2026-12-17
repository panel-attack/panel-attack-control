--- Move through and back out of Mod Management's Characters tab with the keys a player uses
--- On a nested main menu, where the tabs sit above the rows: opens the tab from Settings > Mods, checks it opens on the tabs
--- where it does and down reaches the first row, checks up from the first row
--- moves to the tabs and down comes back, picks the first row up with the move key and checks x drops it but stays on the tab,
--- then leaves the tab for Settings > Mods with x and, reopened, with Escape. Where each row had a pane beside the list: checks
--- up from the first row wraps to the last and down wraps back, enters the first row's pane with z and checks x leaves the pane
--- but stays on the tab, then leaves the same two ways.
--- On the old flat main menu, where Mod Management has tabs above its rows: opens it from the options, checks up from the first row
--- reaches the tabs and down
--- comes back, moves down to the Back row and shoots it, checks down stops there and up returns to the row above, then leaves
--- for the options from the Back row with x (back), z (select) and Escape. Where Mod Management is a menu of tabs, each a grid
--- of rows with a back button below: moves down onto the back button and shoots it, checks up returns to the last row and down
--- from the button wraps to the first, then leaves the tab from the button with x, z and Escape.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local function list()
  return gameState.getTopScene().menuScreen.listWithPreview
end

-- Fails unless Mod Management shows with the row selected and its pane entered or not
---@param bot ScriptBot
---@param what string what was just pressed
---@param row integer
---@param inPane boolean
local function expectRow(bot, what, row, inPane)
  if bot:getSceneName() ~= "ModManagementScene" then
    bot:fail(what .. ": expected Mod Management, on " .. tostring(bot:getSceneName()))
  end
  local selected = list().menu.selectedIndex
  if selected ~= row or menus.isPaneEntered(list()) ~= inPane then
    bot:fail(string.format("%s: expected row %d %s, on row %d %s", what, row, inPane and "in its pane" or "",
                           selected, menus.isPaneEntered(list()) and "in its pane" or ""))
  end
  bot:log(what .. ": row " .. selected .. (inPane and " in its pane" or ""))
end

-- the title of the page leaving mod management returns to: Mods where Settings > Mods opened a page, Settings otherwise
local pageBelow

-- Leaves the tab with the key and fails unless that returned to the main menu's page that opened it
---@param bot ScriptBot
---@param key string
local function leaveWith(bot, key)
  bot:tap(key, 20)
  bot:waitForScene("MainMenuScene", menus.SCENE_FRAMES)
  local title = menus.getShownMenuTitle()
  bot:log(key .. " left the tab for " .. tostring(title))
  if title ~= pageBelow then
    bot:fail(key .. " left the tab for " .. tostring(title) .. " rather than " .. tostring(pageBelow))
  end
end

-- what takes the presses on Mod Management, by the name expectFocus is given
local FOCUS_NAMES = {rows = "the rows", tabs = "the tabs", moving = "the row picked up"}

-- Fails unless Mod Management shows with the row selected, the tabs or the rows taking the presses and the row picked up or not
---@param bot ScriptBot
---@param what string what was just pressed
---@param row integer
---@param focus "rows"|"tabs"|"moving" where the presses go: the rows, the tabs, or the row picked up
local function expectFocus(bot, what, row, focus)
  if bot:getSceneName() ~= "ModManagementScene" then
    bot:fail(what .. ": expected Mod Management, on " .. tostring(bot:getSceneName()))
  end
  local selected = gameState.getTopScene().rowsMenu.selectedIndex
  local shownFocus = gameState.getTopScene().isTabsFocused and "tabs" or (gameState.getTopScene().movingNode and "moving" or "rows")
  if selected ~= row or shownFocus ~= focus then
    bot:fail(string.format("%s: expected row %d with %s taking presses, on row %d with %s", what, row, FOCUS_NAMES[focus], selected,
                           FOCUS_NAMES[shownFocus]))
  end
  bot:log(what .. ": row " .. selected .. ", " .. FOCUS_NAMES[focus] .. " taking presses")
end

-- The tab on the nested main menu where the tabs sit above the rows, left for Settings > Mods
---@param bot ScriptBot
local function checkTabsAboveRows(bot)
  -- mod management opens on its tabs, or on a checkout from before it did, on its first row
  if gameState.getTopScene().isTabsFocused then
    expectFocus(bot, "opened the screen", 1, "tabs")
    bot:tap("down", 6)
  end
  expectFocus(bot, "opened the tab", 1, "rows")
  bot:tap("up", 6)
  expectFocus(bot, "up from the first row", 1, "tabs")
  bot:wait(10)
  bot:takeShot("tabs-focused")
  bot:tap("down", 6)
  expectFocus(bot, "down from the tabs", 1, "rows")

  bot:tap(menus.PLAYER_KEYS[1].tauntUp, 10)
  expectFocus(bot, "the move key on the first row", 1, "moving")
  bot:takeShot("row-picked-up")
  bot:tapBack(10)
  expectFocus(bot, "x with a row picked up", 1, "rows")

  leaveWith(bot, "x")
  pageBelow = menus.openModManagement(bot)
  leaveWith(bot, "escape")
end

-- The tab on a nested main menu whose list has a pane per row, left for Settings
---@param bot ScriptBot
local function checkMenuScreenTab(bot)
  local rowCount = #list().menu.menuItems
  expectRow(bot, "opened the tab", 1, false)

  bot:tap("up", 6)
  expectRow(bot, "up from the first row", rowCount, false)
  bot:tap("down", 6)
  expectRow(bot, "down from the last row", 1, false)
  bot:wait(10)
  bot:takeShot("characters-tab")

  bot:tapSelect(10)
  expectRow(bot, "z on the first row", 1, true)
  bot:takeShot("row-pane")
  bot:tapBack(10)
  expectRow(bot, "x in the pane", 1, false)

  leaveWith(bot, "x")
  pageBelow = menus.openModManagement(bot)
  leaveWith(bot, "escape")
end

-- Fails unless the old Mod Management hands its inputs to the menu, the rows or the back button
---@param bot ScriptBot
---@param mode "Menu" | "Grid" | "Back"
---@param what string what was just pressed
local function expectMode(bot, mode, what)
  if bot:getState().modReceiveMode ~= mode then
    bot:fail(what .. ": expected " .. mode .. ", receiving " .. tostring(bot:getState().modReceiveMode))
  end
  bot:log(what .. ": " .. mode .. ", cursor on row " .. gameState.getTopScene().cursor.selectedGridPos.y)
end

-- Opens the Characters tab if the old Mod Management's menu shows, and moves down until the back button has the focus
---@param bot ScriptBot
local function toBackButton(bot)
  if bot:getState().modReceiveMode == "Menu" then
    menus.chooseEntry(bot, "mod_manage_characters", true)
    expectMode(bot, "Grid", "opened the tab")
  end
  for _ = 1, 200 do
    if bot:getState().modReceiveMode == "Back" then
      return
    end
    bot:tap("down", 4)
  end
  bot:fail("down never reached the back button")
end

-- Mod Management on the old flat main menu before it had tabs: a menu of tabs, each opening a grid of rows with a back button
-- below them that leaves for the menu
---@param bot ScriptBot
local function checkBackButtonTab(bot)
  toBackButton(bot)
  bot:wait(10)
  bot:takeShot("back-button")
  local lastRow = gameState.getTopScene().cursor.target.gridHeight
  bot:tap("up", 6)
  expectMode(bot, "Grid", "up from the back button")
  if gameState.getTopScene().cursor.selectedGridPos.y ~= lastRow then
    bot:fail("up did not return to the last row " .. lastRow)
  end
  bot:tap("down", 6)
  expectMode(bot, "Back", "down from the last row")
  bot:tap("down", 6)
  expectMode(bot, "Grid", "down from the back button")
  if gameState.getTopScene().cursor.selectedGridPos.y ~= 1 then
    bot:fail("down from the back button did not wrap to the first row")
  end

  for _, key in ipairs({"x", "z", "escape"}) do
    toBackButton(bot)
    bot:tap(key, 6)
    expectMode(bot, "Menu", key .. " on the back button")
  end
end

-- Fails unless the rows have the presses with the row at the index selected, or the tabs have them
---@param bot ScriptBot
---@param what string what was just pressed
---@param row integer? the row expected selected, nil when the tabs are expected to have the presses
local function expectRowOrTabs(bot, what, row)
  local modManagement = gameState.getTopScene()
  if bot:getSceneName() ~= "ModManagementScene" then
    bot:fail(what .. ": expected Mod Management, on " .. tostring(bot:getSceneName()))
  end
  if row == nil then
    if not modManagement.isTabsFocused then
      bot:fail(what .. ": expected the tabs, on row " .. modManagement.rowsMenu.selectedIndex)
    end
    bot:log(what .. ": the tabs")
    return
  end
  if modManagement.isTabsFocused or modManagement.rowsMenu.selectedIndex ~= row then
    bot:fail(string.format("%s: expected row %d, on %s", what, row,
                           modManagement.isTabsFocused and "the tabs" or "row " .. modManagement.rowsMenu.selectedIndex))
  end
  bot:log(what .. ": row " .. row)
end

-- Moves down until the Back row, the last, is selected
---@param bot ScriptBot
---@return integer # the Back row's index
local function toBackRow(bot)
  local menu = gameState.getTopScene().rowsMenu
  for _ = 1, 200 do
    if menu.selectedIndex == #menu.menuItems then
      return menu.selectedIndex
    end
    bot:tap("down", 4)
  end
  bot:fail("down never reached the back row")
  return menu.selectedIndex
end

-- Leaves Mod Management with the key and fails unless that returned to the options
---@param bot ScriptBot
---@param key string
local function leaveFromOld(bot, key)
  bot:tap(key, 20)
  bot:waitForScene("OptionsMenuScene", menus.SCENE_FRAMES)
  bot:log(key .. " left Mod Management for the options")
end

-- Mod Management on the old flat main menu: tabs above a list of rows that ends in a Back row; up from the first row reaches
-- the tabs and down from them the first row, the list stops at its ends, and Back leaves for the options
---@param bot ScriptBot
local function checkBackRow(bot)
  expectRowOrTabs(bot, "opened", 1)
  bot:tap("up", 6)
  expectRowOrTabs(bot, "up from the first row", nil)
  bot:tap("down", 6)
  expectRowOrTabs(bot, "down from the tabs", 1)

  local backRow = toBackRow(bot)
  bot:wait(10)
  bot:takeShot("back-row")
  bot:tap("down", 6)
  expectRowOrTabs(bot, "down from the back row", backRow)
  bot:tap("up", 6)
  expectRowOrTabs(bot, "up from the back row", backRow - 1)

  for _, key in ipairs({"x", "z", "escape"}) do
    if bot:getSceneName() ~= "ModManagementScene" then
      menus.chooseEntry(bot, "mod_manage_title", true)
      bot:waitForScene("ModManagementScene", 120)
    end
    toBackRow(bot)
    leaveFromOld(bot, key)
  end
end

return function(bot)
  menus.waitForMainMenu(bot)
  if menus.isMainMenuNested() then
    pageBelow = menus.openModManagement(bot)
    if gameState.getTopScene().menuScreen then
      checkMenuScreenTab(bot)
    else
      checkTabsAboveRows(bot)
    end
  else
    menus.openModManagement(bot)
    if gameState.getTopScene().rowsMenu then
      checkBackRow(bot)
    else
      checkBackButtonTab(bot)
    end
  end
  bot:quit()
end
