--- Move through and back out of Mod Management's Characters tab with the keys a player uses
--- On a nested main menu: opens the tab from Settings > Mods, checks up from the first row wraps to the last and down wraps
--- back, enters the first row's pane with z and checks x leaves the pane but stays on the tab, then leaves the tab for
--- Settings with x and, reopened, with Escape.
--- On the old flat main menu: opens the tab from the options, moves down past the last row onto the back button and shoots
--- it, checks up returns to the last row and down from the button wraps to the first, then leaves the tab from the button
--- with x (back) and, reopened, with z (select), and finally with Escape.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local function scene()
  return GAME.navigationStack:getActiveScene()
end

local function list()
  return scene().menuScreen.listWithPreview
end

-- Fails unless Mod Management shows with the row selected and its pane entered or not
---@param bot ScriptBot
---@param what string what was just pressed
---@param row integer
---@param inPane boolean
local function expectRow(bot, what, row, inPane)
  if bot:scene() ~= "ModManagement" then
    bot:fail(what .. ": expected Mod Management, on " .. tostring(bot:scene()))
  end
  local selected = list().menu.selectedIndex
  if selected ~= row or list().paneFocused ~= inPane then
    bot:fail(string.format("%s: expected row %d %s, on row %d %s", what, row, inPane and "in its pane" or "",
                           selected, list().paneFocused and "in its pane" or ""))
  end
  bot:log(what .. ": row " .. selected .. (inPane and " in its pane" or ""))
end

-- Leaves the tab with the key and fails unless that returned to Settings > Mods on the main menu
---@param bot ScriptBot
---@param key string
local function leaveWith(bot, key)
  bot:tap(key, 20)
  bot:waitForScene("MainMenu", menus.SCENE_FRAMES)
  local level = scene().menuScreen:getCurrentLevel()
  bot:log(key .. " left the tab for " .. tostring(level.title))
end

-- The tab on the nested main menu: a list with a pane per row, left for Settings
---@param bot ScriptBot
local function checkMenuScreenTab(bot)
  menus.openModManagement(bot)
  local rowCount = #list().menu.menuItems
  expectRow(bot, "opened the tab", 1, false)

  bot:tap("up", 6)
  expectRow(bot, "up from the first row", rowCount, false)
  bot:tap("down", 6)
  expectRow(bot, "down from the last row", 1, false)
  bot:wait(10)
  bot:shot("characters-tab")

  bot:tap("z", 10)
  expectRow(bot, "z on the first row", 1, true)
  bot:shot("row-pane")
  bot:tap("x", 10)
  expectRow(bot, "x in the pane", 1, false)

  leaveWith(bot, "x")
  menus.openModManagement(bot)
  leaveWith(bot, "escape")
end

-- Fails unless the old Mod Management hands its inputs to the menu, the rows or the back button
---@param bot ScriptBot
---@param mode "Menu" | "Grid" | "Back"
---@param what string what was just pressed
local function expectMode(bot, mode, what)
  if bot:state().modReceiveMode ~= mode then
    bot:fail(what .. ": expected " .. mode .. ", receiving " .. tostring(bot:state().modReceiveMode))
  end
  bot:log(what .. ": " .. mode .. ", cursor on row " .. scene().cursor.selectedGridPos.y)
end

-- Opens the Characters tab if the old Mod Management's menu shows, and moves down until the back button has the focus
---@param bot ScriptBot
local function toBackButton(bot)
  if bot:state().modReceiveMode == "Menu" then
    menus.chooseEntry(bot, "mod_manage_characters", true)
    expectMode(bot, "Grid", "opened the tab")
  end
  for _ = 1, 200 do
    if bot:state().modReceiveMode == "Back" then
      return
    end
    bot:tap("down", 4)
  end
  bot:fail("down never reached the back button")
end

-- The tab on the old flat main menu: a grid of rows with a back button below them, left for Mod Management's menu
---@param bot ScriptBot
local function checkBackButtonTab(bot)
  menus.openModManagement(bot)

  toBackButton(bot)
  bot:wait(10)
  bot:shot("back-button")
  local lastRow = scene().cursor.target.gridHeight
  bot:tap("up", 6)
  expectMode(bot, "Grid", "up from the back button")
  if scene().cursor.selectedGridPos.y ~= lastRow then
    bot:fail("up did not return to the last row " .. lastRow)
  end
  bot:tap("down", 6)
  expectMode(bot, "Back", "down from the last row")
  bot:tap("down", 6)
  expectMode(bot, "Grid", "down from the back button")
  if scene().cursor.selectedGridPos.y ~= 1 then
    bot:fail("down from the back button did not wrap to the first row")
  end

  for _, key in ipairs({"x", "z", "escape"}) do
    toBackButton(bot)
    bot:tap(key, 6)
    expectMode(bot, "Menu", key .. " on the back button")
  end
end

return function(bot)
  menus.toMainMenu(bot)
  if menus.onMenuScreen() then
    checkMenuScreenTab(bot)
  else
    checkBackButtonTab(bot)
  end
  bot:quit()
end
