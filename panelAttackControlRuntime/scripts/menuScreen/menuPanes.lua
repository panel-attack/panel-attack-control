--- Move between the Settings panes with the mouse and the keyboard, checking where input goes after each step
--- Enters General's pane, clicks the Audio row in the list and checks Audio's pane is the one entered with only Audio marked
--- opened, backs out to the list, then changes the fixed scale in Graphics and checks leaving the pane stops showing the
--- game scale. Photographs every step and puts the scale type back. Needs a checkout whose menu levels have onLeave.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- the window position of a canvas point, the inverse of Game:transform_coordinates
---@param x number
---@param y number
---@return number x
---@return number y
local function toWindow(x, y)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
end

---@param bot ScriptBot
---@param entry string
local function selectRow(bot, entry)
  if not bot:selectEntry(entry, {exact = true}) then
    bot:fail("no row " .. entry .. ", highlighted: " .. tostring(bot:selectedText()))
  end
end

---@return table menuScreen
local function menuScreen()
  local scenes = GAME.navigationStack.scenes
  return scenes[#scenes].menuScreen
end

-- Returns the list row of the title in the current level
---@param title string
---@return table row
local function listRow(title)
  local list = menuScreen().listWithPreview
  for index, row in ipairs(menuScreen():getCurrentLevel().rows) do
    if row.title == title then
      return list.menu.menuItems[index]
    end
  end
end

---@param bot ScriptBot
---@param title string
local function clickListRow(bot, title)
  local item = listRow(title)
  local x, y = item:getScreenPos()
  local windowX, windowY = toWindow(x + item.layoutRect.width / 2, y + item.layoutRect.height / 2)
  love.event.push("mousepressed", windowX, windowY, 1, false, 1)
  bot:wait(2)
  love.event.push("mousereleased", windowX, windowY, 1, false, 1)
  bot:wait(20)
end

-- Logs where input goes and which list rows are marked opened
---@param bot ScriptBot
---@return string? paneTitle the title of the entered pane's level, nil in the list
---@return string[] openedTitles
local function describe(bot, step)
  local screen = menuScreen()
  local list = screen.listWithPreview
  local paneTitle = menus.isPaneEntered(list) and list.paneRow and list.paneRow.pane.title or nil
  local opened = {}
  for index, row in ipairs(screen:getCurrentLevel().rows) do
    if menus.isRowOpened(list.menu.menuItems[index]) then
      opened[#opened + 1] = row.title
    end
  end
  bot:log(step .. ": pane " .. tostring(paneTitle) .. ", opened rows {" .. table.concat(opened, ", ") .. "}, list on "
          .. tostring(screen:getCurrentLevel().rows[list.menu.selectedIndex].title))
  return paneTitle, opened
end

return function(bot)
  menus.toMainMenu(bot)
  selectRow(bot, "menu_settings")
  bot:tap("z", 20)

  selectRow(bot, "op_general")
  bot:tap("z", 20)
  local pane = describe(bot, "entered General")
  if pane ~= "op_general" then
    bot:fail("open didn't enter General's pane")
  end
  bot:shot("general-entered")

  clickListRow(bot, "op_audio")
  local opened
  pane, opened = describe(bot, "clicked Audio from General's pane")
  if pane ~= "op_audio" or #opened ~= 1 or opened[1] ~= "op_audio" then
    bot:fail("clicking Audio from General's pane should enter Audio's pane with only Audio opened")
  end
  bot:shot("audio-clicked-from-general")

  bot:tap("escape", 20)
  pane, opened = describe(bot, "escape from Audio's pane")
  if pane or #opened ~= 0 then
    bot:fail("escape should leave the pane with no row opened")
  end
  bot:tap("down", 10)
  describe(bot, "down in the list")
  bot:shot("list-after-escape")

  selectRow(bot, "op_graphics")
  bot:tap("z", 20)
  selectRow(bot, "op_scale")
  local scaleType = config.gameScaleType
  local fixedValue = config.gameScaleFixedValue
  for _ = 1, 3 do
    if config.gameScaleType == "fixed" then
      break
    end
    bot:tap("right", 20)
  end
  if config.gameScaleType ~= "fixed" then
    bot:fail("right on op_scale never picked fixed, highlighted: " .. tostring(bot:selectedText()) .. ", scale "
             .. tostring(config.gameScaleType))
  end
  selectRow(bot, "op_scale_fixed_value")
  bot:tap("right", 20)
  bot:log("scale went from " .. tostring(scaleType) .. " to fixed " .. tostring(config.gameScaleFixedValue)
          .. ", showing the game scale for " .. string.format("%.1f", GAME.showGameScaleUntil - GAME.timer) .. "s")
  if GAME.showGameScaleUntil <= GAME.timer then
    bot:fail("changing the scale should show the game scale")
  end
  bot:shot("graphics-scale-changed")
  bot:tap("escape", 20)
  describe(bot, "escape from Graphics' pane")
  bot:log("after leaving Graphics, showing the game scale for " .. string.format("%.1f", GAME.showGameScaleUntil - GAME.timer) .. "s")
  if GAME.showGameScaleUntil > GAME.timer then
    bot:fail("leaving Graphics should stop showing the game scale")
  end
  bot:shot("graphics-left")

  bot:tap("z", 20)
  selectRow(bot, "op_scale_fixed_value")
  bot:tap("left", 20)
  bot:log("fixed scale put back to " .. tostring(config.gameScaleFixedValue) .. ", was " .. tostring(fixedValue))
  selectRow(bot, "op_scale")
  for _ = 1, 3 do
    if config.gameScaleType == scaleType then
      break
    end
    bot:tap("left", 10)
  end
  bot:tap("escape", 20)
  bot:quit()
end
