--- Check what a click does on a menu button, a slider, a scrolling menu, a text field and a carousel
--- Clicks through the main menu and the options with the mouse: a button acts when the click is released inside it and
--- not when it lands or is released outside, a slider follows a drag, a drag along mod management's list scrolls it,
--- leaving the row or button it started on as it was, when the list is longer than its frame, the system info text opens with select, scrolls with a drag when it is longer than its frame and closes with back, a text field starts editing on the release, and a carousel spins with a drag and stays as it is
--- on a tap.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")

local originalIsDown = love.mouse.isDown
local isMouseDown = false

local function toWindow(x, y)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
end

---@param bot ScriptBot
---@param x number canvas x
---@param y number canvas y
local function mouseDown(bot, x, y)
  local windowX, windowY = toWindow(x, y)
  isMouseDown = true
  love.event.push("mousepressed", windowX, windowY, 1, false, 1)
  bot:wait(3)
end

-- Moves the held mouse to the point in steps, as a hand does
---@param bot ScriptBot
---@param fromX number
---@param fromY number
---@param toX number
---@param toY number
local function mouseMove(bot, fromX, fromY, toX, toY)
  for step = 1, 6 do
    local windowX, windowY = toWindow(fromX + (toX - fromX) * step / 6, fromY + (toY - fromY) * step / 6)
    love.event.push("mousemoved", windowX, windowY, 0, 0, false)
    bot:wait(2)
  end
end

---@param bot ScriptBot
---@param x number
---@param y number
local function mouseUp(bot, x, y)
  local windowX, windowY = toWindow(x, y)
  isMouseDown = false
  love.event.push("mousereleased", windowX, windowY, 1, false, 1)
  bot:wait(3)
end

---@param element table
---@return number x the canvas x of the element's center
---@return number y
local function centerOf(element)
  local x, y = element:getScreenPos()
  return x + element.layoutRect.width / 2, y + element.layoutRect.height / 2
end

---@return table scene
local function topScene()
  local scenes = GAME.navigationStack.scenes
  return scenes[#scenes]
end

-- Returns the first element in the tree the test accepts, parents before children
---@param element table
---@param test fun(element: table): boolean
---@return table?
local function findElement(element, test)
  if test(element) then
    return element
  end
  for _, child in ipairs(element.children) do
    local found = findElement(child, test)
    if found then
      return found
    end
  end
end

-- Returns the item of the scene's active menu whose label contains the text
---@param bot ScriptBot
---@param text string
---@return table item
local function menuItem(bot, text)
  local menu = ScriptRunner.activeMenu(topScene())
  for _, item in ipairs(menu.menuItems) do
    local label = findElement(item, function(element) return type(element.text) == "string" and element.text:find(text, 1, true) ~= nil end)
    if label then
      return item
    end
  end
  bot:fail("no menu item containing " .. text)
end

---@param bot ScriptBot
---@param text string
---@return number x
---@return number y
local function buttonCenter(bot, text)
  local item = menuItem(bot, text)
  return centerOf(item.textButton or item)
end

-- The center of a menu entry's button once it holds still, as a menu scrolling its selection into view moves it for a while
---@param bot ScriptBot
---@param text string
---@return number x
---@return number y
local function settledButtonCenter(bot, text)
  local x, y = buttonCenter(bot, text)
  for _ = 1, 30 do
    bot:wait(4)
    local nextX, nextY = buttonCenter(bot, text)
    if nextX == x and nextY == y then
      return x, y
    end
    x, y = nextX, nextY
  end
  bot:fail(text .. " never stopped moving, last at " .. x .. ", " .. y)
end

---@param bot ScriptBot
local function checkButton(bot)
  -- the main menu has more rows than fit, so the selection brings the options row into view first
  if not bot:selectEntry("mm_options") then
    bot:fail("no options entry in the main menu, highlighted: " .. tostring(bot:selectedText()))
  end
  local x, y = settledButtonCenter(bot, "mm_options")
  mouseDown(bot, x, y)
  bot:wait(20)
  if bot:scene() ~= "MainMenuScene" then
    bot:fail("the button acted when the click landed: " .. bot:stateSummary())
  end
  mouseMove(bot, x, y, x + 500, y)
  mouseUp(bot, x + 500, y)
  bot:wait(30)
  if bot:scene() ~= "MainMenuScene" then
    bot:fail("the button acted on a release outside it: " .. bot:stateSummary())
  end
  bot:log("a click held on the button and released outside it did nothing")

  x, y = settledButtonCenter(bot, "mm_options")
  mouseDown(bot, x, y)
  mouseUp(bot, x, y)
  bot:waitForScene("OptionsMenuScene", 120)
  bot:log("a click released on the button opened the options")
end

---@param bot ScriptBot
local function checkSlider(bot)
  local x, y = buttonCenter(bot, "op_audio")
  mouseDown(bot, x, y)
  mouseUp(bot, x, y)
  bot:wait(30)
  if topScene().activeMenuName ~= "audioMenu" then
    bot:fail("a click on the audio button opened " .. tostring(topScene().activeMenuName))
  end
  local slider = findElement(menuItem(bot, "op_vol_sfx"), function(element) return element.onDrag ~= nil end)
  local original = slider.value
  local left, top = slider:getScreenPos()
  local sliderY = top + slider.layoutRect.height / 2
  local fromX = left + slider.layoutRect.width * 0.2
  local toX = left + slider.layoutRect.width * 0.8
  mouseDown(bot, fromX, sliderY)
  local low = slider.value
  mouseMove(bot, fromX, sliderY, toX, sliderY)
  mouseUp(bot, toX, sliderY)
  local high = slider.value
  bot:log("the slider went from " .. low .. " to " .. high .. " with the drag")
  if high <= low then
    bot:fail("the drag did not raise the slider")
  end
  if topScene().activeMenuName ~= "audioMenu" then
    bot:fail("the drag left the audio menu for " .. tostring(topScene().activeMenuName))
  end
  slider:setValue(original, true)
  menus.chooseEntry(bot, "back", true)
  bot:wait(20)
end

-- Drags the list of a grid of mod management's rows from one of its buttons, when it holds more rows than fit, where mod
-- management is a menu of tabs each opening a grid: the list scrolls and the button presses nothing
---@param bot ScriptBot
---@param scene table
local function checkGridScroll(bot, scene)
  local container = scene.scrollContainer
  local maxY = 0
  for index = 1, 3 do
    while scene.menu.selectedIndex ~= index do
      bot:tap("down", 6)
    end
    local tab = bot:selectedText()
    bot:tap("z", 30)
    maxY = select(2, container:getMaxScroll())
    bot:log("mod management's " .. tostring(tab) .. " list reaches " .. maxY .. " canvas pixels past its frame")
    if maxY > 0 then
      break
    end
    bot:tap("x", 20)
    if not scene.menu.isVisible then
      bot:tap("x", 20)
    end
  end
  if maxY == 0 then
    bot:log("NOT CHECKED: none of mod management's lists has more rows than fit, so none scrolls")
    return
  end
  local top = select(2, container:getScreenPos())
  local button = findElement(container, function(element)
    local _, y = element:getScreenPos()
    return element.activate ~= nil and element.children ~= nil and y > top + 120 and y < top + container.layoutRect.height - 40
  end)
  local activations = 0
  local activate = button.activate
  button.activate = function(...)
    activations = activations + 1
    return activate(...)
  end
  local x, y = centerOf(button)
  local scrolledTo = container.scrollY
  mouseDown(bot, x, y)
  mouseMove(bot, x, y, x, y - 100)
  mouseUp(bot, x, y - 100)
  bot:wait(20)
  button.activate = nil
  bot:log("the list scrolled from " .. scrolledTo .. " to " .. container.scrollY .. " canvas pixels with the drag, of " .. maxY
    .. "; the " .. tostring(button.TYPE) .. " the drag started on acted " .. activations .. " times")
  if container.scrollY == scrolledTo then
    bot:fail("the drag did not scroll the list")
  end
  if activations > 0 or bot:scene() ~= "ModManagementScene" then
    bot:fail("the drag pressed the button it started on: " .. bot:stateSummary())
  end
end

-- Drags mod management's list from a row's name, when a tab holds more rows than fit: the list scrolls and the row keeps
-- its status, stays where it is and opens nothing
---@param bot ScriptBot
local function checkScroll(bot)
  menus.chooseEntry(bot, "mod_manage_title", true)
  bot:waitForScene("ModManagementScene", 120)
  bot:wait(30)
  local scene = topScene()
  if not scene.rowsMenu then
    checkGridScroll(bot, scene)
    return
  end
  local list = scene.rowsMenu
  local maxY = 0
  for tabIndex = 1, #scene.tabGroup.buttons do
    maxY = select(2, list:getMaxScroll())
    bot:log("mod management's tab " .. tabIndex .. " list reaches " .. maxY .. " canvas pixels past its frame")
    if maxY > 0 or tabIndex == #scene.tabGroup.buttons then
      break
    end
    -- up from the first row reaches the tabs, right opens the next tab and down returns to its rows
    bot:tap("up", 10)
    bot:tap("right", 20)
    bot:tap("down", 10)
  end
  if maxY == 0 then
    bot:log("NOT CHECKED: none of mod management's lists has more rows than fit, so none scrolls")
    return
  end
  local _, top = list:getScreenPos()
  local rowIndex
  for index, item in ipairs(scene.rowItems) do
    local _, y = item:getScreenPos()
    if item.isVisible and y > top + 120 then
      rowIndex = index
      break
    end
  end
  if not rowIndex then
    bot:fail("no row of mod management's list starts 120 canvas pixels below its top")
  end
  local row = scene.rowItems[rowIndex]
  local statusBefore = row.statusGroup and row.statusGroup.selectedIndex
  local rowCount = #scene.rowItems
  local x, y = row.title:getScreenPos()
  x, y = x + 4, y + 4
  local scrolledTo = list.scrollY
  mouseDown(bot, x, y)
  mouseMove(bot, x, y, x, y - 100)
  mouseUp(bot, x, y - 100)
  bot:wait(20)
  bot:log("the list scrolled from " .. scrolledTo .. " to " .. list.scrollY .. " canvas pixels with the drag, of " .. maxY)
  if list.scrollY == scrolledTo then
    bot:fail("the drag did not scroll the list")
  end
  if bot:scene() ~= "ModManagementScene" or scene.movingNode ~= nil or #scene.rowItems ~= rowCount
    or (row.statusGroup and row.statusGroup.selectedIndex) ~= statusBefore then
    bot:fail("the drag changed the row it started on: " .. bot:stateSummary())
  end
end

-- Opens the options' system info text, drags it when it is longer than its frame, and leaves it with back
---@param bot ScriptBot
local function checkScrollingText(bot)
  menus.openOptionsPage(bot, "op_about")
  menus.chooseEntry(bot, "op_system_info")
  bot:wait(30)
  local scene = topScene()
  if scene.activeMenuName ~= "systemInfo" then
    bot:fail("select on the system info entry opened " .. tostring(scene.activeMenuName))
  end
  local text = scene.menus.systemInfo
  local _, maxY = text:getMaxScroll()
  if maxY > 0 then
    local x, y = centerOf(text)
    local scrolledTo = text.scrollY
    mouseDown(bot, x, y)
    mouseMove(bot, x, y, x, y - 150)
    mouseUp(bot, x, y - 150)
    bot:wait(10)
    bot:log("the system info text scrolled from " .. scrolledTo .. " to " .. text.scrollY .. " canvas pixels with a drag of 150 up, of " .. maxY)
    if text.scrollY >= scrolledTo then
      bot:fail("the drag did not scroll the text up")
    end
  else
    bot:log("NOT CHECKED: the system info text fits its frame, so a drag has nothing to scroll")
  end
  bot:tap("down", 10)
  bot:tap("x", 20)
  if scene.activeMenuName ~= "aboutMenu" then
    bot:fail("back on the system info text went to " .. tostring(scene.activeMenuName))
  end
  bot:log("select opened the system info text and back left it for the about menu")
end

---@param bot ScriptBot
local function checkTextField(bot)
  menus.openMainMenuEntry(bot, "mm_set_name", "SetNameMenuScene")
  bot:wait(10)
  local field = topScene().nameField
  field:stopEditing()
  bot:wait(5)
  local x, y = centerOf(field)
  mouseDown(bot, x, y)
  bot:wait(10)
  if field.isEditing then
    bot:fail("the text field started editing when the click landed")
  end
  mouseMove(bot, x, y, x, y + 300)
  mouseUp(bot, x, y + 300)
  if field.isEditing then
    bot:fail("the text field started editing on a release outside it")
  end
  mouseDown(bot, x, y)
  mouseUp(bot, x, y)
  bot:wait(5)
  if not field.isEditing then
    bot:fail("the text field did not start editing on a click")
  end
  bot:log("the text field started editing when the click was released inside it")
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", 60)
end

---@param bot ScriptBot
local function checkCarousel(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  bot:wait(30)
  local scene = topScene()
  local carousel = findElement(scene.ui.stageSelection, function(element) return element.passengers ~= nil end)
  if #carousel.passengers < 2 then
    bot:log("NOT CHECKED: the stage carousel has " .. #carousel.passengers .. " passenger, so it cannot spin")
    return
  end
  local x, y = centerOf(carousel)
  local selected = carousel.selectedId
  local function focusSummary()
    local parts = {}
    for _, source in ipairs(scene:getInputSources()) do
      local focusers = carousel.focusedFrom or carousel.focusedBy
      parts[#parts + 1] = tostring(focusers ~= nil and focusers[source] ~= nil)
    end
    return table.concat(parts, ",") .. " cursor on " .. tostring(bot:state().cursorElement)
  end
  local focusBefore = focusSummary()
  mouseDown(bot, x, y)
  mouseUp(bot, x, y)
  bot:wait(10)
  if carousel.selectedId ~= selected then
    bot:fail("a tap spun the carousel from " .. selected .. " to " .. carousel.selectedId)
  end
  if focusSummary() ~= focusBefore then
    bot:fail("a tap changed the carousel's focus from " .. focusBefore .. " to " .. focusSummary())
  end
  bot:log("a tap left the carousel on passenger " .. selected .. ", focus " .. focusBefore)

  mouseDown(bot, x, y)
  mouseMove(bot, x, y, x + 50, y)
  mouseUp(bot, x + 50, y)
  bot:wait(10)
  if carousel.selectedId == selected then
    bot:fail("a drag of 50 canvas pixels did not spin the carousel")
  end
  bot:log("a drag spun the carousel from passenger " .. selected .. " to " .. carousel.selectedId)
  mouseDown(bot, x, y)
  mouseMove(bot, x, y, x - 50, y)
  mouseUp(bot, x - 50, y)
  bot:wait(10)
  if carousel.selectedId ~= selected then
    bot:fail("dragging back left the carousel on " .. carousel.selectedId .. ", not " .. selected)
  end
  if bot:scene() ~= "CharacterSelectVsSelfScene" then
    bot:fail("the drags left character select: " .. bot:stateSummary())
  end
end

return function(bot)
  love.mouse.isDown = function(button, ...)
    if button == 1 then
      return isMouseDown
    end
    return originalIsDown(button, ...)
  end
  menus.toMainMenu(bot)
  checkButton(bot)
  checkSlider(bot)
  checkScroll(bot)
  for _ = 1, 8 do
    if bot:scene() == "MainMenuScene" then
      break
    end
    bot:tap("x", 20)
  end
  bot:waitForScene("MainMenuScene", 120)
  checkScrollingText(bot)
  for _ = 1, 8 do
    if bot:scene() == "MainMenuScene" then
      break
    end
    bot:tap("x", 20)
  end
  bot:waitForScene("MainMenuScene", 120)
  checkTextField(bot)
  checkCarousel(bot)
  love.mouse.isDown = originalIsDown
  bot:quit()
end
