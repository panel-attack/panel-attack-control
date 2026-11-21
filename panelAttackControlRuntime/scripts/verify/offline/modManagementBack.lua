--- Move through and back out of Mod Management's Characters tab with the keys a player uses
--- Opens the tab from Settings > Mods, checks up from the first row wraps to the last and down wraps back, enters the first
--- row's pane with z and checks x leaves the pane but stays on the tab, then leaves the tab for Settings with x and, reopened,
--- with Escape.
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

return function(bot)
  menus.toMainMenu(bot)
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
  bot:quit()
end
