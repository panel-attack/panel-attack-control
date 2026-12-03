--- Paint into the puzzle editor's garbage queue and check the buffer after each step
--- Opens a garbage chain puzzle in the editor and clicks and drags through the game's touch handler, since love's event queue cannot carry a drag.
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local touchHandler = require("client.src.ui.touchHandler")

local SET = "puzzle_set_name_novice_garbage_chains"
local SCENE_FRAMES = 60 * 30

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
  menu.currentPuzzleSetIndices = indices
  menu:openPuzzleEditor(set, 1)
  bot:waitForScene("PuzzleEditorScene", SCENE_FRAMES)
end

---@param queue PuzzleEditorGarbageQueue
local function cellCenter(queue, row, column)
  local x, y = queue:cellPosition(row, column)
  return x + queue.cellSize / 2, y + queue.cellSize / 2
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  bot:wait(30)
  openEditor(bot)
  bot:wait(30)

  local editor = gameState.currentScene()
  if not editor.garbageGrid then
    bot:fail("this checkout's puzzle editor has no garbage queue; it comes with the improved clear puzzles work")
  end
  local queue = editor.garbageQueue
  local before = editor.garbageGrid:toString()
  bot:log("buffer before: " .. before .. " rows=" .. editor.garbageGrid:rowCount())
  bot:shot("editor_queue_before")

  -- a click with colour 3 on the empty row above the last one reaches it with grey in between
  editor.selectedPanelType = 3
  local x, y = cellCenter(queue, editor.garbageGrid:rowCount() + 1, 2)
  touchHandler:touch(x, y)
  if touchHandler.touchedElement ~= queue then
    local under = touchHandler.touchedElement and touchHandler.touchedElement.id
    bot:fail("the queue is not what is under the mouse at " .. x .. "," .. y .. ": " .. tostring(under))
  end
  bot:wait(5)
  touchHandler:release(x, y)
  bot:wait(10)
  local afterAppend = editor.garbageGrid:toString()
  bot:log("buffer after append: " .. afterAppend .. " rows=" .. editor.garbageGrid:rowCount())
  if afterAppend ~= before .. "93" then
    bot:fail("expected a grey entry and a 3 appended")
  end
  bot:shot("editor_queue_appended")

  -- painting empty across the first three cells of row 1 marks them, and release shifts everything back
  editor.selectedPanelType = 0
  touchHandler:touch(cellCenter(queue, 1, 1))
  touchHandler:drag(cellCenter(queue, 1, 2))
  touchHandler:drag(cellCenter(queue, 1, 3))
  bot:wait(10)
  bot:log("marked: " .. tostring(editor.garbageGrid:isMarkedForRemoval(1, 1)) .. " buffer still " .. editor.garbageGrid:toString())
  bot:shot("editor_queue_marked")
  touchHandler:release(cellCenter(queue, 1, 3))
  bot:wait(10)
  local afterRemove = editor.garbageGrid:toString()
  bot:log("buffer after remove: " .. afterRemove)
  if afterRemove ~= afterAppend:sub(4) then
    bot:fail("expected the first three entries gone and the rest shifted")
  end
  bot:shot("editor_queue_removed")
  bot:log("status: " .. editor.statusLabel.text .. " originalPuzzle.garbageBuffer=" .. editor.originalPuzzle.garbageBuffer)
end
