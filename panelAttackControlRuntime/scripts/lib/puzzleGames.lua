-- Starts the missions' puzzles from the puzzle menu and plays them with a player's keys, for the scripts that play puzzles.
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")

local puzzleGames = {}

-- The engine stack of the first player of the match on screen: the puzzle's, while a puzzle is played
---@return Stack? # nil while no match is on screen or it has no stacks yet
function puzzleGames.findEngineStack()
  local match = gameState.findCurrentMatch()
  local stack = match and match.stacks and match.stacks[1]

  return stack and stack.engine
end

-- The engine stack findEngineStack finds, for a script that runs while a match is played
---@return Stack
function puzzleGames.getEngineStack()
  return assert(puzzleGames.findEngineStack(), "no stack is being played")
end

-- Moves the puzzle cursor until its left half is on the row and column
---@param bot ScriptBot
---@param keys table the player's keys
---@param row integer
---@param column integer
function puzzleGames.movePuzzleCursorTo(bot, keys, row, column)
  for _ = 1, 24 do
    local state = bot:getState()
    if state.cursorRow == row and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= row then
      bot:tap(state.cursorRow > row and keys.down or keys.up, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached row " .. row .. " column " .. column .. ": " .. bot:summarizeState())
end

-- Leaves the result screen with the player's own swap key and waits for the puzzle it offers
---@param bot ScriptBot
---@param keys table the player's keys
function puzzleGames.goToOfferedPuzzle(bot, keys)
  -- the result screen ignores presses for its first second and only reads the player's own keys
  bot:wait(menus.RESULT_LOCK_FRAMES)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.scene == "PuzzleGameScene" and state.resultText == nil
  end, menus.SCENE_FRAMES) then
    bot:fail("no puzzle was offered after the result: " .. bot:summarizeState())
  end
  bot:wait(40)
end

-- Starts the puzzle at the index of the set at the indices from the puzzle menu on top, offering the set's later puzzles after it
---@param bot ScriptBot
---@param indices integer[] the path to the set from the menu's root set
---@param puzzleIndex integer
function puzzleGames.startPuzzleAt(bot, indices, puzzleIndex)
  local menu = gameState.getTopScene()
  menu:startGame(menu.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(menu.rootPuzzleSet, indices, puzzleIndex))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
end

-- Starts the puzzle of the named mission set from the puzzle menu on top, offering the set's later puzzles after it
---@param bot ScriptBot
---@param setName string the set's setName
---@param puzzleIndex integer
function puzzleGames.startPuzzle(bot, setName, puzzleIndex)
  puzzleGames.startPuzzleAt(bot, puzzleSetPath.getSetIndices(gameState.getTopScene().rootPuzzleSet, setName), puzzleIndex)
end

-- Swaps at the row and column, then waits for the board to settle
---@param bot ScriptBot
---@param keys table the player's keys
---@param row integer
---@param column integer
function puzzleGames.swapAndSettle(bot, keys, row, column)
  puzzleGames.movePuzzleCursorTo(bot, keys, row, column)
  bot:tap(keys.swap, 10)
  bot:waitForState(function()
    local stack = puzzleGames.findEngineStack()
    return stack == nil or not stack:hasActivePanels()
  end, 600)
end

return puzzleGames
