--- Walk the main menu's menus with the keyboard and the mouse, photographing each one
--- Opens Single Player and Settings from Home with the keyboard and comes back with escape, checking back lands on
--- the row that was opened, then moves the mouse onto Multiplayer, checking that leaves the selection alone, clicks it
--- and photographs the menu it opens, then backs out to Home and checks a back there selects Quit. Needs a checkout whose main
--- menu is nested menus.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")

-- Returns the middle of the second row of the menu shown, Home's Multiplayer, on the canvas
---@return number x
---@return number y
local function getSecondRowCenter()
  return mouse.getCenter(menus.getShownRows(gameState.getTopScene()).menuItems[2])
end

---@param bot ScriptBot
---@param entry string
local function openRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  bot:tap("z", 20)
end

return function(bot)
  menus.waitForMainMenu(bot)
  if not menus.isMainMenuNested() then
    bot:fail("this checkout's main menu isn't nested menus")
  end
  bot:tap("down", 10)
  bot:tap("up", 10)
  bot:takeShot("home-keyboard")

  openRow(bot, "menu_single_player")
  bot:log("in Single Player, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  bot:tap("down", 10)
  bot:takeShot("single-player")
  bot:tap("escape", 20)
  if bot:getSelectedEntryLabel() ~= "menu_single_player" then
    bot:fail("back landed on " .. tostring(bot:getSelectedEntryLabel()))
  end

  openRow(bot, "menu_settings")
  bot:takeShot("settings")
  bot:tap("escape", 20)
  if bot:getSelectedEntryLabel() ~= "menu_settings" then
    bot:fail("back landed on " .. tostring(bot:getSelectedEntryLabel()))
  end

  bot:tap("up", 10)
  local rowX, rowY = mouse.toWindow(getSecondRowCenter())
  love.event.push("mousemoved", rowX, rowY, 1, 1, false)
  bot:wait(10)
  bot:log("after moving the mouse onto Multiplayer, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  if bot:getSelectedEntryLabel() ~= "menu_replays" then
    bot:fail("moving the mouse changed the selection")
  end
  bot:takeShot("home-mouse-over")
  love.event.push("mousepressed", rowX, rowY, 1, false, 1)
  bot:wait(2)
  love.event.push("mousereleased", rowX, rowY, 1, false, 1)
  bot:wait(20)
  bot:log("after clicking, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  if bot:getSelectedEntryLabel() ~= "menu_versus" then
    bot:fail("clicking Multiplayer did not open it")
  end
  bot:takeShot("multiplayer-mouse")
  bot:tap("escape", 20)
  if bot:getSelectedEntryLabel() ~= "menu_multiplayer" then
    bot:fail("back from Multiplayer landed on " .. tostring(bot:getSelectedEntryLabel()))
  end
  -- a back on Quit would quit, so the check stops at the selection
  bot:tap("escape", 20)
  bot:log("a back on Home selects " .. tostring(bot:getSelectedEntryLabel()))
  if bot:getSelectedEntryLabel() ~= "mm_quit" then
    bot:fail("a back on Home selected " .. tostring(bot:getSelectedEntryLabel()) .. " rather than Quit")
  end
  bot:takeShot("home-back-selects-quit")
  bot:quit()
end
