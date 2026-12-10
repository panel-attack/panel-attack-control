--- Pick a color in the puzzle editor with a click and paint panels with a click and a drag
--- Opens a puzzle in the editor, checks a palette button takes the color when the click on it is released, that a
--- click on the stack paints the panel under it, and that a drag along a row paints every panel it crosses.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")
local puzzleEditor = require("tools.panelAttackControlRuntime.scripts.lib.puzzleEditor")

local SET = "puzzle_set_name_novice_garbage_chains"
local SCENE_FRAMES = 60 * 30
local PAINT_ROW = 5

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {"z"})
  bot:wait(30)
  puzzleEditor.openEditor(bot, SET, SCENE_FRAMES)
  bot:wait(30)
  mouse.useDrivenButton()

  local editor = gameState.getTopScene()
  local panels = editor.match.stacks[1].engine.panels
  local palette = editor.paletteButtons[3]
  local before = editor.selectedPanelType
  local x, y = mouse.getCenter(palette.button)
  mouse.sendMouseDown(bot, x, y)
  bot:wait(10)
  if editor.selectedPanelType ~= before then
    bot:fail("the palette button took its color when the click landed")
  end
  mouse.sendMouseUp(bot, x, y)
  if editor.selectedPanelType ~= palette.color then
    bot:fail("a click on the palette button of color " .. tostring(palette.color) .. " left color " .. tostring(editor.selectedPanelType))
  end
  bot:log("a click released on the palette button chose color " .. tostring(palette.color))

  local overlay = editor.puzzleStackOverlay
  local firstX, firstY = puzzleEditor.findPanelPoint(bot, overlay, PAINT_ROW, 1)
  local lastX, lastY = puzzleEditor.findPanelPoint(bot, overlay, PAINT_ROW, 4)
  local function describeRowColors()
    local colors = {}
    for column = 1, 6 do
      colors[column] = panels[PAINT_ROW][column].color
    end
    return table.concat(colors, " ")
  end
  bot:log("row " .. PAINT_ROW .. " before: " .. describeRowColors())
  mouse.sendMouseDown(bot, firstX, firstY)
  mouse.sendMouseUp(bot, firstX, firstY)
  bot:log("row " .. PAINT_ROW .. " after a click on column 1: " .. describeRowColors())
  if panels[PAINT_ROW][1].color ~= palette.color then
    bot:fail("the click did not paint the panel in column 1")
  end
  mouse.sendMouseDown(bot, firstX, firstY)
  mouse.moveMouse(bot, firstX, firstY, lastX, lastY, 12)
  mouse.sendMouseUp(bot, lastX, lastY)
  bot:log("row " .. PAINT_ROW .. " after a drag from column 1 to 4: " .. describeRowColors())
  for column = 1, 4 do
    if panels[PAINT_ROW][column].color ~= palette.color then
      bot:fail("the drag did not paint the panel in column " .. column)
    end
  end
  if editor.selectedPanelType ~= palette.color or bot:getSceneName() ~= "PuzzleEditorScene" then
    bot:fail("painting changed the chosen color or left the editor: " .. bot:summarizeState())
  end
  bot:takeShot("painted-row")
  mouse.restoreMouse()
  bot:quit()
end
