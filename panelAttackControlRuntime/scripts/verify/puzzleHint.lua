--- Ask for a hint on a moves puzzle and check the cursor lands where the recorded solution swaps
--- Opens a Classic puzzle from the puzzle menu, presses the player's hint key and waits for the hint's
--- cursor movement to finish, then compares the cursor with the puzzle's first swap. The default,
--- Classic Set 2 #2, holds down for 19 frames in its solution, so it swaps on the bottom row.
--- @arg set the setName of the puzzle set, default puzzle_set_name_classic_set_2
--- @arg puzzle the puzzle's number in the set, default 2
--- @arg row the row the first swap is on, default 1
--- @arg column the column the first swap is on, default 1
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")

local HINT_FRAMES = 60 * 10
local SETTLE_FRAMES = 30

-- Starts the puzzle from the menu by its set's index path; set entries are labeled with localized names
---@param bot ScriptBot
---@param setName string
---@param puzzleIndex integer
local function startPuzzle(bot, setName, puzzleIndex)
  local menu = gameState.getTopScene()
  local indices = puzzleSetPath.findSetIndices(menu.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no puzzle set named " .. setName)
  end
  menu.currentPuzzleSetIndices = indices
  menu:startGame(menu.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(menu.rootPuzzleSet, indices, puzzleIndex))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
end

return function(bot)
  local setName = bot:getArg("set", "puzzle_set_name_classic_set_2")
  local puzzleIndex = tonumber(bot:getArg("puzzle", "2"))
  local row = tonumber(bot:getArg("row", "1"))
  local column = tonumber(bot:getArg("column", "1"))

  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  startPuzzle(bot, setName, puzzleIndex)
  bot:wait(60)
  local keys = menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]
  bot:log("before the hint: " .. bot:summarizeState())
  bot:takeShot("before-hint")

  bot:hold(keys.tauntDown, 1)
  local reached = bot:waitForState(function(state)
    return state.cursorRow == row and state.cursorColumn == column
  end, HINT_FRAMES)
  bot:wait(SETTLE_FRAMES)
  local state = bot:getState()
  bot:log("after the hint: " .. bot:summarizeState())
  bot:takeShot("after-hint")
  if not reached or state.cursorRow ~= row or state.cursorColumn ~= column then
    bot:fail("the hint left the cursor on row " .. tostring(state.cursorRow) .. " column " .. tostring(state.cursorColumn)
      .. ", the solution swaps on row " .. row .. " column " .. column)
  end
  bot:log("the hint put the cursor on row " .. row .. " column " .. column)
  bot:quit()
end
