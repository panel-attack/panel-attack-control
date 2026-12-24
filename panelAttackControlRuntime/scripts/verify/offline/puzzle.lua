--- Play the first Classic puzzle: fail it, reset it, solve it, and leave from the next one
--- Steps the set's level slider and random colors toggle and puts both back, on the set's Options menu where each set is a menu
--- of its own and on the set's menu before, holds the hint key, moves the cursor and resets the puzzle, makes the wrong swap and
--- checks the puzzle is lost and offered again, makes the right swap and checks it is solved, then leaves the next puzzle from
--- the pause menu.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

-- Classic Set 1 Puzzle 1 has three panels on the bottom row with a gap in column 3 and one swap to spend.
-- The cursor starts on row 7 above them and covers its column and the one to its right.
local START_ROW, BOTTOM_ROW = 7, 1
local WRONG_COLUMN, RIGHT_COLUMN = 3, 2

-- Moves the puzzle cursor until it covers the column on the bottom row
---@param bot ScriptBot
---@param keys table the player's keys
---@param column integer
local function movePuzzleCursorToBottomRow(bot, keys, column)
  for _ = 1, 12 do
    local state = bot:getState()
    if state.cursorRow == BOTTOM_ROW and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= BOTTOM_ROW then
      bot:tap(keys.down, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached row " .. BOTTOM_ROW .. " column " .. column .. ": " .. bot:summarizeState())
end

-- Whether the set's menu has a row opening an Options menu of its own, holding the level and random colors
---@return boolean
local function hasOptionsRow()
  local rows = menus.findRowsHolder(GAME.navigationStack:getActiveScene())
  for _, row in ipairs(rows and rows.shownRows or {}) do
    if row.title == loc("mm_options") then
      return true
    end
  end
  return false
end

-- Swaps and waits for the puzzle's verdict, then leaves the result with the player's own swap key
---@param bot ScriptBot
---@param keys table the player's keys
---@param expected string the localized result
local function swapFor(bot, keys, expected)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 600) then
    bot:fail("the swap did not end the puzzle: " .. bot:summarizeState())
  end
  local result = bot:getState().resultText
  if result ~= expected then
    bot:fail("the puzzle reads '" .. tostring(result) .. "', expected '" .. expected .. "'")
  end
  bot:takeShot(expected == loc("pl_you_win") and "solved" or "lost")
  -- the result screen ignores presses for its first second and only reads the player's own keys
  bot:wait(70)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.scene == "PuzzleGameScene" and state.resultText == nil
  end, menus.SCENE_FRAMES) then
    bot:fail("no next puzzle after '" .. result .. "': " .. bot:summarizeState())
  end
  bot:wait(30)
end

return function(bot)
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local held = menus.getClaimedKeyboardIndex(bot)
  local keys = menus.PLAYER_KEYS[held]
  -- the set's level slider and colors toggle only read the Left and Right of a keyboard no player holds
  local menuKeys = menus.PLAYER_KEYS[3 - held]
  bot:log("the player holds keyboard " .. held)
  bot:takeShot("puzzle-sets")

  menus.chooseEntry(bot, "Classic", true)
  if bot:getState().puzzleDepth ~= 1 then
    bot:fail("choosing Classic did not open it: " .. bot:summarizeState())
  end
  local hasOptionsMenu = hasOptionsRow()
  if hasOptionsMenu then
    menus.chooseEntry(bot, loc("mm_options"), true)
  end
  menus.changeAndRestore(bot, "level", "puzzle_level", menuKeys)
  menus.changeAndRestore(bot, "randomColors", "puzzle_randomColors", menuKeys)
  if hasOptionsMenu then
    menus.leaveMenu(bot)
    if bot:getState().puzzleDepth ~= 1 then
      bot:fail("back from the Options did not return to Classic: " .. bot:summarizeState())
    end
  end

  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  bot:hold(keys.tauntDown, 1)
  bot:takeShot("hint")

  movePuzzleCursorToBottomRow(bot, keys, WRONG_COLUMN)
  bot:tap(keys.tauntUp, 30)
  if bot:getState().cursorRow ~= START_ROW then
    bot:fail("resetting the puzzle left the cursor on row " .. tostring(bot:getState().cursorRow))
  end
  bot:log("reset the puzzle")

  movePuzzleCursorToBottomRow(bot, keys, WRONG_COLUMN)
  swapFor(bot, keys, loc("pl_you_lose"))
  bot:log("the wrong swap lost the puzzle and it was offered again")

  movePuzzleCursorToBottomRow(bot, keys, RIGHT_COLUMN)
  swapFor(bot, keys, loc("pl_you_win"))
  bot:log("the right swap solved the puzzle")

  menus.abortMatch(bot, "PuzzleMenuScene")
  menus.leaveMenu(bot)
  if bot:getState().puzzleDepth ~= 0 then
    bot:fail("back inside the set did not return to the puzzle sets: " .. bot:summarizeState())
  end
  menus.leaveMenu(bot)
  bot:waitForScene("MainMenuScene", 60)
  bot:quit()
end
