-- Opens the puzzle editor and finds where its board is on the canvas, for the scripts that edit a puzzle with the mouse.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")

local puzzleEditor = {}

-- Opens the first puzzle of the named set in the editor from the puzzle menu on top
---@param bot ScriptBot
---@param setName string the set's setName
---@param sceneFrames integer how long to wait for the editor to open
function puzzleEditor.openEditor(bot, setName, sceneFrames)
  local menu = gameState.getTopScene()
  local indices = puzzleSetPath.findSetIndices(menu.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no set named " .. setName)
  end
  local set = menu.rootPuzzleSet
  for _, index in ipairs(indices) do
    set = set.puzzleSets[index]
  end
  menu:openPuzzleEditor(set, 1, indices)
  bot:waitForScene("PuzzleEditorScene", sceneFrames)
end

-- Returns a canvas point inside the panel of the stack, found by asking the overlay which panel each point is over
---@param bot ScriptBot
---@param overlay table the editor's puzzle stack overlay
---@param row integer
---@param column integer
---@return number x
---@return number y
function puzzleEditor.findPanelPoint(bot, overlay, row, column)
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

return puzzleEditor
