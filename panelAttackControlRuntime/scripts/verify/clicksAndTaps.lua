--- Check what a click does on a menu button, a slider, a scrolling menu, a text field and a carousel
--- Clicks through the main menu and Settings, or an older checkout's options, with the mouse: a button acts when the click
--- is released inside it and not when it lands or is released outside, a slider follows a drag, a drag along mod
--- management's list scrolls it, leaving the row or button it started on as it was, when the list is longer than its frame,
--- the system info text opens with select, scrolls with a drag when it is longer than its frame and closes with back, a
--- text field starts editing on the release, and a carousel spins with a drag and stays as it is on a tap.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")
local uiTree = require("tools.panelAttackControlRuntime.scripts.lib.uiTree")
local ScriptRunner = require("tools.panelAttackControlRuntime.ScriptRunner")

-- Returns the item of the scene's active menu whose label contains the text
---@param text string
---@return table item
local function getMenuItem(text)
  local menu = assert(ScriptRunner.getActiveMenu(gameState.getTopScene()), "the scene shows no menu")
  for _, item in ipairs(menu.menuItems) do
    local label = ScriptRunner.getEntryLabel(item)
    if label and label:find(text, 1, true) then
      return item
    end
  end
  error("no menu item containing " .. text)
end

---@param text string
---@return number x
---@return number y
local function getButtonCenter(text)
  local item = getMenuItem(text)
  return mouse.getCenter(item.textButton or item)
end

-- The center of a menu entry's button once it holds still, as a menu scrolling its selection into view moves it for a while
---@param bot ScriptBot
---@param text string
---@return number x
---@return number y
local function waitForSettledButtonCenter(bot, text)
  local x, y = getButtonCenter(text)
  for _ = 1, 30 do
    bot:wait(4)
    local nextX, nextY = getButtonCenter(text)
    if nextX == x and nextY == y then
      return x, y
    end
    x, y = nextX, nextY
  end
  bot:fail(text .. " never stopped moving, last at " .. x .. ", " .. y)
  return x, y
end

-- Returns whether the main menu is on the menu a script starts from: Home, or the only menu of an older checkout
---@param bot ScriptBot
---@return boolean
local function isOnFirstMenu(bot)
  if menus.isMainMenuNested() then
    return menus.isOnHome()
  end
  return bot:getSceneName() == "MainMenuScene"
end

-- Backs out to the menu a script starts from
---@param bot ScriptBot
local function goBackToFirstMenu(bot)
  for _ = 1, 8 do
    if isOnFirstMenu(bot) then
      return
    end
    bot:tapBack(20)
  end
  bot:fail("back never reached the main menu's first menu: " .. bot:summarizeState())
end

---@param bot ScriptBot
local function checkButton(bot)
  local isNested = menus.isMainMenuNested()
  local entry = "mm_options"
  if isNested then
    entry = "menu_settings"
  end
  -- an older main menu has more rows than fit, so the selection brings the row into view first
  if not bot:selectEntry(entry) then
    bot:fail("no " .. entry .. " entry in the main menu, highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  local x, y = waitForSettledButtonCenter(bot, entry)
  mouse.sendMouseDown(bot, x, y)
  bot:wait(20)
  if not isOnFirstMenu(bot) then
    bot:fail("the button acted when the click landed: " .. bot:summarizeState())
  end
  mouse.moveMouse(bot, x, y, x + 500, y, 6)
  mouse.sendMouseUp(bot, x + 500, y)
  bot:wait(30)
  if not isOnFirstMenu(bot) then
    bot:fail("the button acted on a release outside it: " .. bot:summarizeState())
  end
  bot:log("a click held on the button and released outside it did nothing")

  x, y = waitForSettledButtonCenter(bot, entry)
  mouse.sendMouseDown(bot, x, y)
  mouse.sendMouseUp(bot, x, y)
  if not isNested then
    bot:waitForScene("OptionsMenuScene", 120)
  elseif not bot:waitForState(function()
    return menus.getShownMenuTitle() == entry
  end, 120) then
    bot:fail("a click on " .. entry .. " opened " .. tostring(menus.getShownMenuTitle()))
  end
  bot:log("a click released on the button opened " .. entry)
end

-- Returns whether the page of audio settings is shown: Settings > Audio, or the older options menu's page
---@return boolean
local function isOnAudioPage()
  if menus.isMainMenuNested() then
    return menus.getShownMenuTitle() == "op_audio"
  end
  return gameState.getTopScene().activeMenuName == "audioMenu"
end

---@param bot ScriptBot
local function checkSlider(bot)
  local x, y = waitForSettledButtonCenter(bot, "op_audio")
  mouse.sendMouseDown(bot, x, y)
  mouse.sendMouseUp(bot, x, y)
  bot:wait(30)
  if not isOnAudioPage() then
    bot:fail("a click on the audio button did not open the audio settings: " .. bot:summarizeState())
  end
  local slider = uiTree.getElement(getMenuItem("op_vol_sfx"), function(element) return element.onDrag ~= nil end)
  local original = slider.value
  local left, top = slider:getScreenPos()
  local sliderY = top + slider.layoutRect.height / 2
  local fromX = left + slider.layoutRect.width * 0.2
  local toX = left + slider.layoutRect.width * 0.8
  mouse.sendMouseDown(bot, fromX, sliderY)
  local low = slider.value
  mouse.moveMouse(bot, fromX, sliderY, toX, sliderY, 6)
  mouse.sendMouseUp(bot, toX, sliderY)
  local high = slider.value
  bot:log("the slider went from " .. low .. " to " .. high .. " with the drag")
  if high <= low then
    bot:fail("the drag did not raise the slider")
  end
  if not isOnAudioPage() then
    bot:fail("the drag left the audio settings: " .. bot:summarizeState())
  end
  slider:setValue(original, true)
  menus.leaveMenu(bot)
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
    local tab = bot:getSelectedEntryLabel()
    bot:tapSelect(30)
    maxY = select(2, container:getMaxScroll())
    bot:log("mod management's " .. tostring(tab) .. " list reaches " .. maxY .. " canvas pixels past its frame")
    if maxY > 0 then
      break
    end
    bot:tapBack(20)
    if not scene.menu.isVisible then
      bot:tapBack(20)
    end
  end
  if maxY == 0 then
    bot:log("NOT CHECKED: none of mod management's lists has more rows than fit, so none scrolls")
    return
  end
  local top = select(2, container:getScreenPos())
  local button = uiTree.getElement(container, function(element)
    local _, y = element:getScreenPos()
    return element.activate ~= nil and element.children ~= nil and y > top + 120 and y < top + container.layoutRect.height - 40
  end)
  local activations = 0
  local activate = button.activate
  button.activate = function(...)
    activations = activations + 1
    return activate(...)
  end
  local x, y = mouse.getCenter(button)
  local scrolledTo = container.scrollY
  mouse.sendMouseDown(bot, x, y)
  mouse.moveMouse(bot, x, y, x, y - 100, 6)
  mouse.sendMouseUp(bot, x, y - 100)
  bot:wait(20)
  button.activate = nil
  bot:log("the list scrolled from " .. scrolledTo .. " to " .. container.scrollY .. " canvas pixels with the drag, of " .. maxY
    .. "; the " .. tostring(button.TYPE) .. " the drag started on acted " .. activations .. " times")
  if container.scrollY == scrolledTo then
    bot:fail("the drag did not scroll the list")
  end
  if activations > 0 or bot:getSceneName() ~= "ModManagementScene" then
    bot:fail("the drag pressed the button it started on: " .. bot:summarizeState())
  end
end

-- Drags mod management's list from a row's name, when a tab holds more rows than fit: the list scrolls and the row keeps
-- its status, stays where it is and opens nothing
---@param bot ScriptBot
local function checkScroll(bot)
  if menus.isMainMenuNested() then
    menus.openModManagementFromSettings(bot)
  else
    menus.chooseEntry(bot, "mod_manage_title", true)
    bot:waitForScene("ModManagementScene", 120)
  end
  bot:wait(30)
  local scene = gameState.getTopScene()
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
  mouse.sendMouseDown(bot, x, y)
  mouse.moveMouse(bot, x, y, x, y - 100, 6)
  mouse.sendMouseUp(bot, x, y - 100)
  bot:wait(20)
  bot:log("the list scrolled from " .. scrolledTo .. " to " .. list.scrollY .. " canvas pixels with the drag, of " .. maxY)
  if list.scrollY == scrolledTo then
    bot:fail("the drag did not scroll the list")
  end
  if bot:getSceneName() ~= "ModManagementScene" or scene.movingNode ~= nil or #scene.rowItems ~= rowCount
    or (row.statusGroup and row.statusGroup.selectedIndex) ~= statusBefore then
    bot:fail("the drag changed the row it started on: " .. bot:summarizeState())
  end
end

-- Returns the system info text on display: the scroller of its own scene, or the older options menu's page
---@return table? text nil while it isn't shown
local function findSystemInfoText()
  local scene = gameState.getTopScene()
  if scene.activeMenuName then
    return scene.activeMenuName == "systemInfo" and scene.menus.systemInfo or nil
  end
  return scene.infoScroller
end

-- Opens the system info text, drags it when it is longer than its frame, and leaves it with back
---@param bot ScriptBot
local function checkScrollingText(bot)
  menus.openOptionsPage(bot, "op_about")
  menus.chooseEntry(bot, "system_info")
  bot:wait(30)
  local text = assert(findSystemInfoText(), "select on the system info entry did not open its text")
  local _, maxY = text:getMaxScroll()
  if maxY > 0 then
    local x, y = mouse.getCenter(text)
    local scrolledTo = text.scrollY
    mouse.sendMouseDown(bot, x, y)
    mouse.moveMouse(bot, x, y, x, y - 150, 6)
    mouse.sendMouseUp(bot, x, y - 150)
    bot:wait(10)
    bot:log("the system info text scrolled from " .. scrolledTo .. " to " .. text.scrollY
      .. " canvas pixels with a drag of 150 up, of " .. maxY)
    -- a scrolled text counts down from 0 on an older checkout
    if math.abs(text.scrollY) <= math.abs(scrolledTo) then
      bot:fail("the drag did not scroll the text")
    end
  else
    bot:log("NOT CHECKED: the system info text fits its frame, so a drag has nothing to scroll")
  end
  bot:tap("down", 10)
  bot:tapBack(20)
  if findSystemInfoText() or isOnFirstMenu(bot) then
    bot:fail("back on the system info text did not return to the menu it was opened from: " .. bot:summarizeState())
  end
  bot:log("select opened the system info text and back left it for the menu it was opened from")
end

---@param bot ScriptBot
local function checkTextField(bot)
  menus.openMainMenuEntry(bot, "mm_set_name", "SetNameMenuScene")
  bot:wait(10)
  local field = gameState.getTopScene().nameField
  field:stopEditing()
  bot:wait(5)
  local x, y = mouse.getCenter(field)
  mouse.sendMouseDown(bot, x, y)
  bot:wait(10)
  if field.isEditing then
    bot:fail("the text field started editing when the click landed")
  end
  mouse.moveMouse(bot, x, y, x, y + 300, 6)
  mouse.sendMouseUp(bot, x, y + 300)
  if field.isEditing then
    bot:fail("the text field started editing on a release outside it")
  end
  mouse.sendMouseDown(bot, x, y)
  mouse.sendMouseUp(bot, x, y)
  bot:wait(5)
  if not field.isEditing then
    bot:fail("the text field did not start editing on a click")
  end
  bot:log("the text field started editing when the click was released inside it")
  -- the field takes typed keys, back among them, so escape, its cancel, leaves it
  bot:tap("escape", 10)
  bot:waitForScene("MainMenuScene", 60)
end

---@param bot ScriptBot
local function checkCarousel(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  bot:wait(30)
  local scene = gameState.getTopScene()
  local carousel = uiTree.getElement(scene.ui.stageSelection, function(element) return element.passengers ~= nil end)
  if #carousel.passengers < 2 then
    bot:log("NOT CHECKED: the stage carousel has " .. #carousel.passengers .. " passenger, so it cannot spin")
    return
  end
  local x, y = mouse.getCenter(carousel)
  local selected = carousel.selectedId
  local function describeFocus()
    local parts = {}
    for _, source in ipairs(scene:getInputSources()) do
      local focusers = carousel.focusedFrom or carousel.focusedBy
      parts[#parts + 1] = tostring(focusers ~= nil and focusers[source] ~= nil)
    end
    return table.concat(parts, ",") .. " cursor on " .. tostring(bot:getState().cursorElement)
  end
  local focusBefore = describeFocus()
  mouse.sendMouseDown(bot, x, y)
  mouse.sendMouseUp(bot, x, y)
  bot:wait(10)
  if carousel.selectedId ~= selected then
    bot:fail("a tap spun the carousel from " .. selected .. " to " .. carousel.selectedId)
  end
  if describeFocus() ~= focusBefore then
    bot:fail("a tap changed the carousel's focus from " .. focusBefore .. " to " .. describeFocus())
  end
  bot:log("a tap left the carousel on passenger " .. selected .. ", focus " .. focusBefore)

  mouse.sendMouseDown(bot, x, y)
  mouse.moveMouse(bot, x, y, x + 50, y, 6)
  mouse.sendMouseUp(bot, x + 50, y)
  bot:wait(10)
  if carousel.selectedId == selected then
    bot:fail("a drag of 50 canvas pixels did not spin the carousel")
  end
  bot:log("a drag spun the carousel from passenger " .. selected .. " to " .. carousel.selectedId)
  mouse.sendMouseDown(bot, x, y)
  mouse.moveMouse(bot, x, y, x - 50, y, 6)
  mouse.sendMouseUp(bot, x - 50, y)
  bot:wait(10)
  if carousel.selectedId ~= selected then
    bot:fail("dragging back left the carousel on " .. carousel.selectedId .. ", not " .. selected)
  end
  if bot:getSceneName() ~= "CharacterSelectVsSelfScene" then
    bot:fail("the drags left character select: " .. bot:summarizeState())
  end
end

return function(bot)
  mouse.useDrivenButton()
  menus.waitForMainMenu(bot)
  checkButton(bot)
  checkSlider(bot)
  checkScroll(bot)
  goBackToFirstMenu(bot)
  checkScrollingText(bot)
  goBackToFirstMenu(bot)
  checkTextField(bot)
  checkCarousel(bot)
  mouse.restoreMouse()
  bot:quit()
end
