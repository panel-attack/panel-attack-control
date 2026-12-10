--- Mix mouse clicks with keyboard focus and log what each step did, for comparing two checkouts
--- Each case clicks through the game's touch handler while the keyboard has, or has not, entered an
--- element, and logs an "obs" line after every step: values, focus and scene. Run it on two checkouts
--- and diff the obs lines; it fails only when it cannot reach the next step.
--- The twoPlayer case does it in local 2p Vs with both keyboards claimed, clicking one player's selectors
--- while the other player's keyboard is inside theirs.
--- @required case  characterSelect, twoPlayer, pause or editor
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local touchHandler = require("client.src.ui.touchHandler")

local KEYS = menus.PLAYER_KEYS[1]

-- whether an element has focus, on the per input source API or the older boolean field
local function isFocused(element, inputSource)
  if type(element.hasFocus) == "function" then
    return element:hasFocus(inputSource)
  end
  return element.hasFocus == true
end

-- what a cursor has handed its player's inputs to, on either API
local function describeCursorFocus(cursor)
  local child
  local inputSource = cursor.player.inputSource
  if cursor.focusedChild and inputSource then
    child = cursor.focusedChild[inputSource]
    -- a cursor that focuses the cell it is on, or its content, has handed them to what that focuses
    local content = cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x).content
    if child and (child.TYPE == "GridElement" or child == content) then
      child = child.focusedChild[inputSource]
    end
  else
    child = cursor.focused
  end
  return child and tostring(child.TYPE) or "nothing"
end

local function clickAt(bot, x, y)
  touchHandler:touch(x, y)
  bot:wait(3)
  touchHandler:release(x, y)
  bot:wait(10)
end

local function clickElement(bot, element)
  local x, y = element:getScreenPos()
  clickAt(bot, x + element.layoutRect.width / 2, y + element.layoutRect.height / 2)
end

-- the screen x of a level's tick on a level slider
local function getLevelTickX(slider, level)
  local x = slider:getScreenPos()
  local count = slider.max - slider.min + 1
  return x + slider.layoutRect.width * (level - slider.min + 0.5) / count
end

local function clickLevel(bot, slider, level)
  local _, y = slider:getScreenPos()
  clickAt(bot, getLevelTickX(slider, level), y + slider.layoutRect.height / 2)
end

local function findDescendant(element, predicate)
  if predicate(element) then
    return element
  end
  for _, child in ipairs(element.children or {}) do
    local found = findDescendant(child, predicate)
    if found then
      return found
    end
  end
end

-- the scene on top once it has built the named field, since a pushed scene sits on the stack before it loads
local function waitForSceneWithField(bot, field)
  bot:waitForState(function()
    local scene = gameState.getTopScene()
    return scene ~= nil and scene[field] ~= nil
  end, menus.SCENE_FRAMES)
  local scene = gameState.getTopScene()
  if not scene[field] then
    bot:fail("the scene never built " .. field .. ": " .. bot:summarizeState())
  end
  return scene
end

local function findGridContent(scene, description)
  local gridElement = findDescendant(scene.ui.grid, function(element)
    return element.description == description
  end)
  return gridElement and gridElement.content
end

local function checkCharacterSelect(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {KEYS.swap})
  local scene = waitForSceneWithField(bot, "ui")
  local cursor = scene.ui.cursors[1]
  local player = cursor.player
  local slider = findDescendant(findGridContent(scene, "levelSelection"), function(element)
    return element.setValueFromPos ~= nil
  end)
  local panels = findGridContent(scene, "panelSelection")
  if not slider or not panels then
    bot:fail("no level slider or panel selection: " .. bot:summarizeState())
  end

  local function observe(step)
    bot:log(string.format("obs %s: slider=%s level=%s panels=%s cursorAt=%s cursorFocus=%s",
      step, tostring(slider.value), tostring(player.settings.level), tostring(player.settings.panelId),
      tostring(bot:getState().cursorElement), describeCursorFocus(cursor)))
  end

  menus.moveCursorTo(bot, "levelSelection", "left")
  observe("start")
  clickLevel(bot, slider, 8)
  observe("mouse sets level 8 without entering")
  bot:tap(KEYS.swap, 10)
  observe("keyboard enters the level slider")
  clickLevel(bot, slider, 3)
  observe("mouse sets level 3 while inside")
  bot:tap("right", 10)
  observe("keyboard right while inside")
  bot:tap(KEYS.swap, 10)
  observe("keyboard confirms")
  bot:tap(KEYS.swap, 10)
  observe("keyboard enters again")
  clickElement(bot, panels)
  observe("mouse clicks the panel selection while inside the slider")
  bot:tap("left", 10)
  observe("keyboard left after the click")
  bot:tap(KEYS.back, 10)
  observe("keyboard backs out")
  bot:tap("left", 10)
  observe("keyboard left once free")
  bot:takeShot("character-select-mixed")
end

local function pause(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {KEYS.swap})
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  bot:wait(240)
  local scene = gameState.getTopScene()
  local InputSource = package.loaded["client.src.input.InputSource"]
  local anyPlayer = InputSource and InputSource.anyPlayer

  local function observe(step)
    bot:log(string.format("obs %s: paused=%s menuVisible=%s menuFocused=%s selected=%s",
      step, tostring(bot:getState().matchPaused), tostring(scene.pauseMenu.isVisible),
      tostring(isFocused(scene.pauseMenu, anyPlayer)), tostring(bot:getSelectedEntryLabel())))
  end

  local function resumeEntry()
    for _, item in ipairs(scene.pauseMenu.menuItems) do
      if findDescendant(item, function(element) return element.text == "pause_resume" end) then
        return item
      end
    end
    bot:fail("no resume entry in the pause menu")
  end

  observe("running")
  bot:tap(KEYS.start, 20)
  observe("keyboard pauses")
  bot:tap("down", 10)
  observe("keyboard moves down")
  clickElement(bot, resumeEntry())
  bot:wait(20)
  observe("mouse clicks resume")
  bot:tap(KEYS.start, 20)
  observe("keyboard pauses again")
  bot:takeShot("paused-again")
  menus.chooseEntry(bot, "pause_resume", true)
  bot:wait(20)
  observe("keyboard resumes")
end

local function checkEditor(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  local menu = waitForSceneWithField(bot, "rootPuzzleSet")
  -- the first set holding puzzles, depth first, since which sets ship differs between checkouts
  local set = menu.rootPuzzleSet
  local indices = {}
  while not (set.puzzles and #set.puzzles > 0) do
    if not (set.puzzleSets and set.puzzleSets[1]) then
      bot:fail("no puzzle set with puzzles")
    end
    indices[#indices + 1] = 1
    set = set.puzzleSets[1]
  end
  menu:openPuzzleEditor(set, 1, indices)
  bot:waitForScene("PuzzleEditorScene", menus.SCENE_FRAMES)
  local scene = waitForSceneWithField(bot, "palettePanel")

  local function observe(step)
    bot:log(string.format("obs %s: scene=%s panelType=%s status=%s", step, tostring(bot:getSceneName()),
      tostring(scene.selectedPanelType), tostring(scene.statusLabel and scene.statusLabel.text)))
  end

  observe("opened")
  for _, key in ipairs({"left", "right", "up", "down", KEYS.swap, KEYS.back, "return"}) do
    bot:tap(key, 10)
  end
  observe("keyboard presses")
  local buttons = {}
  for _, child in ipairs(scene.palettePanel.children) do
    buttons[#buttons + 1] = child
  end
  for index = 1, math.min(3, #buttons) do
    clickElement(bot, buttons[index])
    observe("mouse clicks palette button " .. index)
  end
  bot:tap("left", 10)
  bot:tap(KEYS.swap, 10)
  observe("keyboard after the clicks")
  bot:takeShot("editor-mixed")
  bot:tap("escape", 30)
  observe("escape")
end

local function checkTwoPlayer(bot)
  menus.openLocalMode(bot, "vs")
  bot:waitForScene("CharacterSelect2pScene", menus.SCENE_FRAMES)
  local keys = menus.PLAYER_KEYS
  menus.claimDevices(bot, {keys[1].swap, keys[2].swap})
  local scene = waitForSceneWithField(bot, "ui")
  -- each player's cursor, level slider and panel carousel, by player number
  local cursors, sliders, carousels = {}, {}, {}
  for _, cursor in ipairs(scene.ui.cursors) do
    local number = cursor.player.playerNumber
    cursors[number] = cursor
    sliders[number] = scene.ui.levelSelection.selectors[cursor.player]
    carousels[number] = scene.ui.panelSelection.selectors[cursor.player]
  end
  if not (cursors[1] and cursors[2] and sliders[1] and sliders[2] and carousels[1] and carousels[2]) then
    bot:fail("two players with a level slider and panel carousel each were not found: " .. bot:summarizeState())
  end

  local function getDescriptionUnder(cursor)
    return cursor:getElementAt(cursor.selectedGridPos.y, cursor.selectedGridPos.x).description
  end

  local function observe(step)
    local parts = {}
    for number = 1, 2 do
      local settings = cursors[number].player.settings
      parts[number] = string.format("p%d slider=%s level=%s panels=%s on=%s focus=%s", number, tostring(sliders[number].value),
        tostring(settings.level), tostring(settings.panelId), tostring(getDescriptionUnder(cursors[number])), describeCursorFocus(cursors[number]))
    end
    bot:log("obs " .. step .. ": " .. table.concat(parts, " | "))
  end

  local function moveOnto(number, description)
    for _ = 1, 12 do
      if getDescriptionUnder(cursors[number]) == description then
        return
      end
      bot:tap(keys[number].left, 8)
    end
    bot:fail("player " .. number .. " never reached " .. description .. ", on " .. getDescriptionUnder(cursors[number]))
  end

  moveOnto(1, "levelSelection")
  moveOnto(2, "levelSelection")
  observe("start")
  bot:tap(keys[1].swap, 10)
  observe("p1 keyboard enters its level slider")
  clickLevel(bot, sliders[2], 3)
  observe("mouse sets p2's level to 3 while p1 is inside its slider")
  bot:tap(keys[1].right, 10)
  observe("p1 keyboard right")
  bot:tap(keys[2].right, 10)
  observe("p2 keyboard right")
  moveOnto(2, "levelSelection")
  bot:tap(keys[2].swap, 10)
  observe("p2 keyboard enters its level slider")
  clickElement(bot, carousels[1])
  observe("mouse clicks p1's panels while both are inside their sliders")
  bot:takeShot("two-player-mixed")
  bot:tap(keys[1].left, 10)
  bot:tap(keys[2].left, 10)
  observe("both keyboards left")
  bot:tap(keys[1].back, 10)
  bot:tap(keys[2].back, 10)
  observe("both keyboards back out")
  bot:tap(keys[1].left, 10)
  bot:tap(keys[2].left, 10)
  observe("both keyboards left once free")
end

local CASES = {characterSelect = checkCharacterSelect, twoPlayer = checkTwoPlayer, pause = pause, editor = checkEditor}

return function(bot)
  local case = CASES[bot:getArg("case") or ""]
  if not case then
    bot:fail("--case must be characterSelect, twoPlayer, pause or editor")
  end
  menus.toMainMenu(bot)
  case(bot)
  bot:log(bot:summarizeState())
  bot:quit()
end
