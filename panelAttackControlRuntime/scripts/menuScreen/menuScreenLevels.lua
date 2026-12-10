--- Walk the main menu's menus with the keyboard and the mouse, photographing each one
--- Opens Single Player and Settings from Home with the keyboard and comes back with escape, checking back lands on
--- the row that was opened, then moves the mouse onto Multiplayer, checking that leaves the selection alone, clicks it
--- and photographs the menu it opens, then backs out to Home and checks a back there selects Quit. Needs a checkout whose main
--- menu is nested menus.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Returns the middle of the second row of the menu shown, Home's Multiplayer, on the canvas
---@return {x: number, y: number}
local function getSecondRowCenter()
  local scenes = GAME.navigationStack.scenes
  local row = menus.getShownRows(scenes[#scenes]).menuItems[2]
  local x, y = row:getScreenPos()
  return {x = x + row.layoutRect.width / 2, y = y + row.layoutRect.height / 2}
end

-- the window position of a canvas point, the inverse of Game:transform_coordinates
---@param point {x: number, y: number}
---@return number x
---@return number y
local function toWindow(point)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (point.x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (point.y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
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
  menus.toMainMenu(bot)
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
  local rowX, rowY = toWindow(getSecondRowCenter())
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
