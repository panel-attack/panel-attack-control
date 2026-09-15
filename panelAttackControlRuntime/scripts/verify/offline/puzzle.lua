--- Play the first Classic puzzle: fail it, reset it, solve it, and leave from the next one
--- Steps the set's level slider and random colors toggle and puts both back, holds the hint key, moves
--- the cursor and resets the puzzle, makes the wrong swap and checks the puzzle is lost and offered again,
--- makes the right swap and checks it is solved, then leaves the next puzzle from the pause menu.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")

-- Classic Set 1 Puzzle 1 has three panels on the bottom row with a gap in column 3 and one swap to spend.
-- The cursor starts on row 7 above them and covers its column and the one to its right.
local START_ROW, BOTTOM_ROW = 7, 1
local WRONG_COLUMN, RIGHT_COLUMN = 3, 2

-- Which keyboard configuration the puzzle's player holds. A game that already ran a one player mode
-- hands the player the keyboard it used then, without asking.
---@param bot ScriptBot
---@return integer
local function claimedKeyboard(bot)
  local player = GAME.battleRoom and GAME.battleRoom.players[1]
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    if player and player.inputConfiguration == configuration and index <= #menus.PLAYER_KEYS then
      return index
    end
  end
  bot:fail("the puzzle player holds no keyboard configuration: " .. bot:stateSummary())

  return 1
end

-- Moves the puzzle cursor until it covers the column on the bottom row
---@param bot ScriptBot
---@param keys table the player's keys
---@param column integer
local function cursorTo(bot, keys, column)
  for _ = 1, 12 do
    local state = bot:state()
    if state.cursorRow == BOTTOM_ROW and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= BOTTOM_ROW then
      bot:tap(keys.down, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached row " .. BOTTOM_ROW .. " column " .. column .. ": " .. bot:stateSummary())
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
    bot:fail("the swap did not end the puzzle: " .. bot:stateSummary())
  end
  local result = bot:state().resultText
  if result ~= expected then
    bot:fail("the puzzle reads '" .. tostring(result) .. "', expected '" .. expected .. "'")
  end
  bot:shot(expected == loc("pl_you_win") and "solved" or "lost")
  -- the result screen ignores presses for its first second and only reads the player's own keys
  bot:wait(70)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.scene == "PuzzleGame" and state.resultText == nil
  end, menus.SCENE_FRAMES) then
    bot:fail("no next puzzle after '" .. result .. "': " .. bot:stateSummary())
  end
  bot:wait(30)
end

return function(bot)
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local held = claimedKeyboard(bot)
  local keys = menus.PLAYER_KEYS[held]
  -- the set's level slider and colors toggle only read the Left and Right of a keyboard no player holds
  local menuKeys = menus.PLAYER_KEYS[3 - held]
  bot:log("the player holds keyboard " .. held)
  bot:shot("puzzle-sets")

  menus.chooseEntry(bot, "Classic", true)
  if bot:state().puzzleDepth ~= 1 then
    bot:fail("choosing Classic did not open it: " .. bot:stateSummary())
  end
  menus.changeAndRestore(bot, "level", "puzzle_level", menuKeys)
  menus.changeAndRestore(bot, "randomColors", "puzzle_randomColors", menuKeys)

  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGame", menus.SCENE_FRAMES)
  bot:wait(60)
  bot:hold(keys.tauntDown, 1)
  bot:shot("hint")

  cursorTo(bot, keys, WRONG_COLUMN)
  bot:tap(keys.tauntUp, 30)
  if bot:state().cursorRow ~= START_ROW then
    bot:fail("resetting the puzzle left the cursor on row " .. tostring(bot:state().cursorRow))
  end
  bot:log("reset the puzzle")

  cursorTo(bot, keys, WRONG_COLUMN)
  swapFor(bot, keys, loc("pl_you_lose"))
  bot:log("the wrong swap lost the puzzle and it was offered again")

  cursorTo(bot, keys, RIGHT_COLUMN)
  swapFor(bot, keys, loc("pl_you_win"))
  bot:log("the right swap solved the puzzle")

  menus.abortMatch(bot, "PuzzleMenu")
  menus.chooseEntry(bot, "back", true)
  if bot:state().puzzleDepth ~= 0 then
    bot:fail("back inside the set did not return to the puzzle sets: " .. bot:stateSummary())
  end
  menus.chooseEntry(bot, "back", true)
  bot:waitForScene("MainMenu", 60)
  bot:quit()
end
