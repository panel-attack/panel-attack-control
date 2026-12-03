--- Mix mouse clicks with keyboard focus and log what each step did, for comparing two checkouts
--- Each case clicks through the game's touch handler while the keyboard has, or has not, entered an
--- element, and logs an "obs" line after every step: values, focus and scene. Run it on two checkouts
--- and diff the obs lines; it fails only when it cannot reach the next step.
--- The lobby case needs a second game in the local lobby, such as verify/lobbyFocus --role=guest.
--- @required case  characterSelect, pause, editor or lobby
--- @arg name  the name to log in with, for the lobby case
--- @arg server  localhost for the lobby case on a local server
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local OnlineRoom = require("tools.panelAttackControlRuntime.scripts.league.OnlineRoom")
local touchHandler = require("client.src.ui.touchHandler")

local KEYS = menus.PLAYER_KEYS[1]

-- whether an element has focus, on the per input source API or the older boolean field
local function focused(element, inputSource)
  if type(element.hasFocus) == "function" then
    return element:hasFocus(inputSource)
  end
  return element.hasFocus == true
end

-- what a cursor has handed its player's inputs to, on either API
local function cursorFocus(cursor)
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
local function sceneWith(bot, field)
  bot:waitForState(function()
    local scene = gameState.currentScene()
    return scene ~= nil and scene[field] ~= nil
  end, menus.SCENE_FRAMES)
  local scene = gameState.currentScene()
  if not scene[field] then
    bot:fail("the scene never built " .. field .. ": " .. bot:stateSummary())
  end
  return scene
end

local function gridContent(scene, description)
  local gridElement = findDescendant(scene.ui.grid, function(element)
    return element.description == description
  end)
  return gridElement and gridElement.content
end

local function characterSelect(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  local scene = sceneWith(bot, "ui")
  local cursor = scene.ui.cursors[1]
  local player = cursor.player
  local slider = findDescendant(gridContent(scene, "levelSelection"), function(element)
    return element.setValueFromPos ~= nil
  end)
  local panels = gridContent(scene, "panelSelection")
  if not slider or not panels then
    bot:fail("no level slider or panel selection: " .. bot:stateSummary())
  end

  local function observe(step)
    bot:log(string.format("obs %s: slider=%s level=%s panels=%s cursorAt=%s cursorFocus=%s",
      step, tostring(slider.value), tostring(player.settings.level), tostring(player.settings.panelId),
      tostring(bot:state().cursorElement), cursorFocus(cursor)))
  end

  local function tickX(level)
    local x = slider:getScreenPos()
    local count = slider.max - slider.min + 1
    return x + slider.layoutRect.width * (level - slider.min + 0.5) / count
  end

  local function clickLevel(level)
    local _, y = slider:getScreenPos()
    clickAt(bot, tickX(level), y + slider.layoutRect.height / 2)
  end

  menus.moveCursorTo(bot, "levelSelection", "left")
  observe("start")
  clickLevel(8)
  observe("mouse sets level 8 without entering")
  bot:tap(KEYS.swap, 10)
  observe("keyboard enters the level slider")
  clickLevel(3)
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
  bot:shot("character-select-mixed")
end

local function pause(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {KEYS.swap})
  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  bot:wait(240)
  local scene = gameState.currentScene()
  local InputSource = package.loaded["client.src.input.InputSource"]
  local anyPlayer = InputSource and InputSource.anyPlayer

  local function observe(step)
    bot:log(string.format("obs %s: paused=%s menuVisible=%s menuFocused=%s selected=%s",
      step, tostring(bot:state().matchPaused), tostring(scene.pauseMenu.isVisible),
      tostring(focused(scene.pauseMenu, anyPlayer)), tostring(bot:selectedText())))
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
  bot:shot("paused-again")
  menus.chooseEntry(bot, "pause_resume", true)
  bot:wait(20)
  observe("keyboard resumes")
end

local function editor(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  local menu = sceneWith(bot, "rootPuzzleSet")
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
  local scene = sceneWith(bot, "palettePanel")

  local function observe(step)
    bot:log(string.format("obs %s: scene=%s panelType=%s status=%s", step, tostring(bot:scene()),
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
  bot:shot("editor-mixed")
  bot:tap("escape", 30)
  observe("escape")
end

local function lobby(bot)
  config.name = bot:arg("name")
  OnlineRoom.enterLobby(bot)
  local scene = gameState.currentScene()
  local InputSource = package.loaded["client.src.input.InputSource"]
  local anyPlayer = InputSource and InputSource.anyPlayer

  local function listFocus()
    local child
    if scene.lobbyMenu.focusedChild then
      child = scene.lobbyMenu.focusedChild[anyPlayer]
    else
      child = scene.lobbyMenu.focused
    end
    if not child then
      return "nothing"
    end
    return child == scene.leaderboard and "leaderboard" or (child == scene.playerSubMenu and "submenu" or tostring(child.TYPE))
  end

  local function observe(step)
    bot:log(string.format("obs %s: submenu=%s board=%s boardFocused=%s toggle=%s listFocus=%s selected=%s scene=%s",
      step, tostring(scene.playerSubMenu ~= nil), tostring(scene.leaderboard.isVisible),
      tostring(focused(scene.leaderboard, anyPlayer)), tostring(scene.leaderboardToggleLabel.text), listFocus(),
      tostring(bot:selectedText()), tostring(bot:scene())))
  end

  local function entryWithText(root, text)
    local label = findDescendant(root, function(element)
      return element.text == text
    end)
    if not label then
      bot:fail("nothing reads " .. text .. ": " .. bot:stateSummary())
    end
    return label
  end

  local function playerEntry()
    for _, child in ipairs(scene.lobbyMenu.children) do
      if child.lobbyType == "player" then
        return child
      end
    end
    bot:fail("no player in the lobby: " .. bot:stateSummary())
  end

  local function keyboardOpenSubmenu()
    local entry = playerEntry()
    for _ = 1, 12 do
      if scene.lobbyMenu.children[scene.lobbyMenu.selectedIndex] == entry then
        break
      end
      bot:tap("down", 8)
    end
    bot:tap("z", 30)
  end

  bot:waitForState(function()
    for _, child in ipairs(scene.lobbyMenu.children) do
      if child.lobbyType == "player" then
        return true
      end
    end
  end, 60 * 120)
  observe("start")
  keyboardOpenSubmenu()
  observe("keyboard opens the submenu")
  clickElement(bot, entryWithText(scene.lobbyMenu, "lb_show_board"))
  observe("mouse clicks show leaderboard while the submenu is open")
  bot:shot("lobby-mouse-board")
  bot:tap("down", 8)
  observe("keyboard down")
  bot:tap("escape", 20)
  observe("keyboard escape")

  bot:selectEntry("lb_show_board")
  bot:tap("z", 30)
  observe("keyboard opens the leaderboard")
  clickElement(bot, entryWithText(scene.lobbyMenu, "lb_hide_board"))
  observe("mouse clicks hide leaderboard")
  bot:tap("down", 8)
  observe("keyboard down")

  keyboardOpenSubmenu()
  observe("keyboard opens the submenu")
  clickElement(bot, entryWithText(scene.playerSubMenu, "back"))
  observe("mouse clicks the submenu's back")

  keyboardOpenSubmenu()
  observe("keyboard opens the submenu")
  clickElement(bot, playerEntry())
  observe("mouse clicks the same player")
  bot:tap("down", 8)
  observe("keyboard down")
  bot:tap("escape", 20)
  observe("keyboard escape")
end

local CASES = {characterSelect = characterSelect, pause = pause, editor = editor, lobby = lobby}

return function(bot)
  local case = CASES[bot:arg("case") or ""]
  if not case then
    bot:fail("--case must be characterSelect, pause, editor or lobby")
  end
  menus.toMainMenu(bot)
  case(bot)
  bot:log(bot:stateSummary())
  bot:quit()
end
