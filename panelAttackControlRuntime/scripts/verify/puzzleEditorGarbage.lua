--- Place garbage on the board in the puzzle editor with its garbage and shock garbage tools
--- Opens a puzzle in the editor, picks the garbage tool with a click, and checks a drag along a row places one block as
--- wide as the drag with a see-through preview while dragging, a drag down two rows places a six wide block two high in
--- place of the block it covers, and a diagonal drag with the shock garbage tool places one row of shock garbage.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")

local SET = "puzzle_set_name_novice_garbage_chains"
local SCENE_FRAMES = 60 * 30
local ROW = 9

local originalIsDown = love.mouse.isDown
local isMouseDown = false

local function toWindow(x, y)
  local canvasWidth, canvasHeight = GAME.globalCanvas:getDimensions()
  return (x - canvasWidth / 2) * GAME.canvasXScale + GAME.canvasX, (y - canvasHeight / 2) * GAME.canvasYScale + GAME.canvasY
end

---@param bot ScriptBot
---@param x number canvas x
---@param y number canvas y
local function sendMouseDown(bot, x, y)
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
local function moveMouse(bot, fromX, fromY, toX, toY)
  for step = 1, 12 do
    local windowX, windowY = toWindow(fromX + (toX - fromX) * step / 12, fromY + (toY - fromY) * step / 12)
    love.event.push("mousemoved", windowX, windowY, 0, 0, false)
    bot:wait(2)
  end
end

---@param bot ScriptBot
---@param x number
---@param y number
local function sendMouseUp(bot, x, y)
  local windowX, windowY = toWindow(x, y)
  isMouseDown = false
  love.event.push("mousereleased", windowX, windowY, 1, false, 1)
  bot:wait(3)
end

---@param bot ScriptBot
local function openEditor(bot)
  local menu = gameState.getTopScene()
  local indices = puzzleSetPath.findSetIndices(menu.rootPuzzleSet, SET)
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
local function findPanelPoint(bot, overlay, row, column)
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

-- Clicks the palette button whose color is the tool and checks the editor took the tool
---@param bot ScriptBot
---@param editor table
---@param tool string "garbage" or "shock_garbage"
local function pickTool(bot, editor, tool)
  for _, paletteButton in ipairs(editor.paletteButtons) do
    if paletteButton.color == tool then
      local x, y = paletteButton.button:getScreenPos()
      x, y = x + paletteButton.button.layoutRect.width / 2, y + paletteButton.button.layoutRect.height / 2
      sendMouseDown(bot, x, y)
      sendMouseUp(bot, x, y)
      local isPicked = tool == "garbage" and editor.garbageMode or tool == "shock_garbage" and editor.shockGarbageMode
      -- a palette that shows the picked tool marks its button; an older one has no such field
      local showsPicked = paletteButton.button.isPicked
      if not isPicked or showsPicked == false then
        bot:fail("a click on the " .. tool .. " palette button did not pick it")
      end
      bot:log("picked " .. tool .. (showsPicked and ", its button shown as picked" or ", the palette shows no picked tool"))
      return
    end
  end
  bot:fail("no " .. tool .. " palette button")
end

-- Describes the block the panel is part of, or what the panel is when it is no garbage
---@param panel table
---@return string
local function describe(panel)
  if not panel.isGarbage then
    return "color " .. tostring(panel.color)
  end
  return (panel.metal and "shock " or "") .. "garbage " .. panel.width .. "x" .. panel.height .. " id " .. panel.garbageId
end

-- Errors unless the panels from the first to the last row and column are one block of that size and kind, at that place
---@param bot ScriptBot
---@param panels table
---@param rows integer[] the first and last row
---@param columns integer[] the first and last column
---@param isShock boolean
local function expectBlock(bot, panels, rows, columns, isShock)
  local first = panels[rows[1]][columns[1]]
  local width, height = columns[2] - columns[1] + 1, rows[2] - rows[1] + 1
  for row = rows[1], rows[2] do
    for column = columns[1], columns[2] do
      local panel = panels[row][column]
      if not panel.isGarbage or panel.garbageId ~= first.garbageId or panel.width ~= width or panel.height ~= height
        or (panel.metal == true) ~= isShock or panel.x_offset ~= column - columns[1] or panel.y_offset ~= row - rows[1] then
        bot:fail("row " .. row .. " column " .. column .. " is " .. describe(panel) .. ", not part of a " .. width .. "x" .. height
          .. (isShock and " shock" or "") .. " block")
      end
    end
  end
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

  local editor = gameState.getTopScene()
  local panels = editor.match.stacks[1].engine.panels
  local overlay = editor.puzzleStackOverlay
  pickTool(bot, editor, "garbage")

  -- a drag along a row shows the block it would place and places it on release
  local fromX, fromY = findPanelPoint(bot, overlay, ROW, 2)
  local toX, toY = findPanelPoint(bot, overlay, ROW, 4)
  local before = describe(panels[ROW][3])
  sendMouseDown(bot, fromX, fromY)
  moveMouse(bot, fromX, fromY, toX, toY)
  local dragEnd = editor.garbageDragCurrent
  if not editor.isDraggingGarbage or not dragEnd or dragEnd.row ~= ROW or dragEnd.column ~= 4 then
    bot:fail("the drag to column 4 is not shown as a garbage drag there")
  end
  if describe(panels[ROW][3]) ~= before then
    bot:fail("the panel under the drag became " .. describe(panels[ROW][3]) .. " before the drag was released")
  end
  bot:takeShot("garbage-preview")
  sendMouseUp(bot, toX, toY)
  expectBlock(bot, panels, {ROW, ROW}, {2, 4}, false)
  bot:log("a drag from column 2 to 4 placed a 3x1 garbage block")

  -- a drag down two rows places a block the board's width, replacing the block it covers
  local belowX, belowY = findPanelPoint(bot, overlay, ROW + 1, 3)
  local startX, startY = findPanelPoint(bot, overlay, ROW, 3)
  sendMouseDown(bot, startX, startY)
  moveMouse(bot, startX, startY, belowX, belowY)
  sendMouseUp(bot, belowX, belowY)
  expectBlock(bot, panels, {ROW, ROW + 1}, {1, 6}, false)
  bot:log("a drag down a row placed a 6x2 garbage block over the 3x1 one")
  bot:takeShot("garbage-two-rows")

  -- shock garbage stays one row high whichever way the drag goes
  pickTool(bot, editor, "shock_garbage")
  local shockFromX, shockFromY = findPanelPoint(bot, overlay, ROW + 3, 1)
  local shockToX, shockToY = findPanelPoint(bot, overlay, ROW + 2, 3)
  sendMouseDown(bot, shockFromX, shockFromY)
  moveMouse(bot, shockFromX, shockFromY, shockToX, shockToY)
  sendMouseUp(bot, shockToX, shockToY)
  expectBlock(bot, panels, {ROW + 3, ROW + 3}, {1, 3}, true)
  if panels[ROW + 2][1].isGarbage and panels[ROW + 2][1].metal then
    bot:fail("the shock garbage reached the row the drag ended on")
  end
  bot:log("a diagonal drag with shock garbage placed a 3x1 shock block on the row it started on")
  if editor.statusLabel.text ~= "* Unsaved changes" then
    bot:fail("placing garbage left the status at " .. tostring(editor.statusLabel.text))
  end
  bot:takeShot("garbage-shock")
  love.mouse.isDown = originalIsDown
  bot:quit()
end
