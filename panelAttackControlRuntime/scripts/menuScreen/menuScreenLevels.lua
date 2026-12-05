--- Walk the main menu's levels with the keyboard and the mouse, photographing each one
--- Opens Single Player and Settings from Home with the keyboard and comes back with escape, checking back lands on
--- the row that was opened, then moves the mouse onto Multiplayer, checking that leaves the selection alone, clicks it
--- and photographs the menu it opens. Needs a checkout whose main menu is a menu screen of levels.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Returns the middle of the second row of the menu the menu screen shows, Home's Multiplayer, on the canvas
---@param menuScreen table a MenuScreen
---@return {x: number, y: number}
local function secondRowMiddle(menuScreen)
  local row = menus.menuScreenRows(menuScreen).menuItems[2]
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
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:selectedText()))
  end
  bot:tap("z", 20)
end

return function(bot)
  menus.toMainMenu(bot)
  local menuScreen = GAME.navigationStack.scenes[#GAME.navigationStack.scenes].menuScreen
  if not menuScreen then
    bot:fail("this checkout's main menu has no menu screen")
  end
  bot:tap("down", 10)
  bot:tap("up", 10)
  bot:shot("home-keyboard")

  openRow(bot, "menu_single_player")
  bot:log("in Single Player, highlighted: " .. tostring(bot:selectedText()))
  bot:tap("down", 10)
  bot:shot("single-player")
  bot:tap("escape", 20)
  if bot:selectedText() ~= "menu_single_player" then
    bot:fail("back landed on " .. tostring(bot:selectedText()))
  end

  openRow(bot, "menu_settings")
  bot:shot("settings")
  bot:tap("escape", 20)
  if bot:selectedText() ~= "menu_settings" then
    bot:fail("back landed on " .. tostring(bot:selectedText()))
  end

  bot:tap("up", 10)
  local rowX, rowY = toWindow(secondRowMiddle(menuScreen))
  love.event.push("mousemoved", rowX, rowY, 1, 1, false)
  bot:wait(10)
  bot:log("after moving the mouse onto Multiplayer, highlighted: " .. tostring(bot:selectedText()))
  if bot:selectedText() ~= "menu_replays" then
    bot:fail("moving the mouse changed the selection")
  end
  bot:shot("home-mouse-over")
  love.event.push("mousepressed", rowX, rowY, 1, false, 1)
  bot:wait(2)
  love.event.push("mousereleased", rowX, rowY, 1, false, 1)
  bot:wait(20)
  bot:log("after clicking, highlighted: " .. tostring(bot:selectedText()))
  if bot:selectedText() ~= "menu_versus" then
    bot:fail("clicking Multiplayer did not open it")
  end
  bot:shot("multiplayer-mouse")
  bot:quit()
end
