--- Pick a color in the puzzle editor with a click and paint panels with a click and a drag
--- Opens a puzzle in the editor, checks a palette button takes the color when the click on it is released, that a
--- click on the stack paints the panel under it, and that a drag along a row paints every panel it crosses.
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")

local SET = "puzzle_set_name_novice_garbage_chains"
local SCENE_FRAMES = 60 * 30
local PAINT_ROW = 5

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

---@param bot ScriptBot
---@param fromX number
---@param fromY number
---@param toX number
---@param toY number
local function mouseMove(bot, fromX, fromY, toX, toY)
  for step = 1, 12 do
    local windowX, windowY = toWindow(fromX + (toX - fromX) * step / 12, fromY + (toY - fromY) * step / 12)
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

---@param bot ScriptBot
local function openEditor(bot)
  local menu = gameState.currentScene()
  local indices = puzzleSetPath.indicesOf(menu.rootPuzzleSet, SET)
  if not indices then
    bot:fail("no set named " .. SET)
  end
  local set = menu.rootPuzzleSet
  for _, index in ipairs(indices) do
    set = set.puzzleSets[index]
  end
  menu:openPuzzleEditor(set, 1, indices)
  bot:waitForScene("PuzzleEditorScene", SCENE_FRAMES)
end

-- Returns a canvas point inside the panel of the stack, found by asking the overlay which panel each point is over
---@param bot ScriptBot
---@param overlay table
---@param row integer
---@param column integer
---@return number x
---@return number y
local function panelPoint(bot, overlay, row, column)
  local detector = overlay.touchInputDetector
  local sumX, sumY, count = 0, 0, 0
  for y = 0, 720, 4 do
    for x = 0, 1280, 4 do
      if detector:isMouseOverStack(x, y) then
        local pointRow, pointColumn = detector:touchedPanelCoordinate(x, y)
        if pointRow == row and pointColumn == column then
          sumX, sumY, count = sumX + x, sumY + y, count + 1
        end
      end
    end
  end
  if count == 0 then
    bot:fail("no point of the canvas is over the panel in row " .. row .. " column " .. column)
  end
  return sumX / count, sumY / count
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {"z"})
  bot:wait(30)
  openEditor(bot)
  bot:wait(30)
  love.mouse.isDown = function(button, ...)
    if button == 1 then
      return isMouseDown
    end
    return originalIsDown(button, ...)
  end

  local editor = gameState.currentScene()
  local panels = editor.match.stacks[1].engine.panels
  local palette = editor.paletteButtons[3]
  local before = editor.selectedPanelType
  local x, y = palette.button:getScreenPos()
  x, y = x + palette.button.layoutRect.width / 2, y + palette.button.layoutRect.height / 2
  mouseDown(bot, x, y)
  bot:wait(10)
  if editor.selectedPanelType ~= before then
    bot:fail("the palette button took its color when the click landed")
  end
  mouseUp(bot, x, y)
  if editor.selectedPanelType ~= palette.color then
    bot:fail("a click on the palette button of color " .. tostring(palette.color) .. " left color " .. tostring(editor.selectedPanelType))
  end
  bot:log("a click released on the palette button chose color " .. tostring(palette.color))

  local overlay = editor.puzzleStackOverlay
  local firstX, firstY = panelPoint(bot, overlay, PAINT_ROW, 1)
  local lastX, lastY = panelPoint(bot, overlay, PAINT_ROW, 4)
  local function rowColors()
    local colors = {}
    for column = 1, 6 do
      colors[column] = panels[PAINT_ROW][column].color
    end
    return table.concat(colors, " ")
  end
  bot:log("row " .. PAINT_ROW .. " before: " .. rowColors())
  mouseDown(bot, firstX, firstY)
  mouseUp(bot, firstX, firstY)
  bot:log("row " .. PAINT_ROW .. " after a click on column 1: " .. rowColors())
  if panels[PAINT_ROW][1].color ~= palette.color then
    bot:fail("the click did not paint the panel in column 1")
  end
  mouseDown(bot, firstX, firstY)
  mouseMove(bot, firstX, firstY, lastX, lastY)
  mouseUp(bot, lastX, lastY)
  bot:log("row " .. PAINT_ROW .. " after a drag from column 1 to 4: " .. rowColors())
  for column = 1, 4 do
    if panels[PAINT_ROW][column].color ~= palette.color then
      bot:fail("the drag did not paint the panel in column " .. column)
    end
  end
  if editor.selectedPanelType ~= palette.color or bot:scene() ~= "PuzzleEditorScene" then
    bot:fail("painting changed the chosen color or left the editor: " .. bot:stateSummary())
  end
  bot:shot("painted-row")
  love.mouse.isDown = originalIsDown
  bot:quit()
end
