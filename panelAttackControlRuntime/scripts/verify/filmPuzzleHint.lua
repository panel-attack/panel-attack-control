--- Film a moves puzzle being played from the puzzle menu with the hint key, a refused swap or touch
--- Writes the game canvas as a PNG every frame into --out, with frames.tsv beside them: one line per
--- frame holding what the script is doing and a readout of the swaps the stack made against the swaps
--- the hint system counted, for a caption track.
--- @required out the absolute directory the frames go into
--- @arg scenario follow (hint then swap, for every swap), refused (the first swap by hand, then a swap on two empty
--- cells, then hints for the rest) or touch, default follow
--- @arg set the setName of the puzzle set, default puzzle_set_name_classic_set_2
--- @arg puzzle the puzzle's number in the set, default 2
--- @arg title what the captions call the puzzle, default the set name and number
--- @arg expect the solution's swaps as row,column pairs separated by ;, for the captions
--- @arg level the puzzle level to play at, default the profile's
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local mouse = require("tools.panelAttackControlRuntime.scripts.lib.mouse")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")

local HINT_FRAMES = 60 * 8
local STILL_FRAMES = 20
local LOOK_FRAMES = 40
local SWAP_FRAMES = 50
local END_FRAMES = 60 * 6
local TOUCH_CLAIM_FRAMES = 90
local TOUCH_STEP_FRAMES = 8
local GARBAGE_FRAMES = 10

---@param text string
---@return {row: integer, column: integer}[]
local function parseSwaps(text)
  local swaps = {}
  for row, column in text:gmatch("(%d+),(%d+)") do
    swaps[#swaps + 1] = {row = tonumber(row), column = tonumber(column)}
  end
  return swaps
end

---@return table? scene the puzzle game on top, if it is
local function findPuzzleGameScene()
  local scene = gameState.getTopScene()
  if sceneNames.getName(scene) == "PuzzleGameScene" then
    return scene
  end
end

-- The puzzle's engine stack while the puzzle game is on top
---@return Stack?
local function findEngineStack()
  return findPuzzleGameScene() and puzzleGames.findEngineStack()
end

-- The swaps the hint system has counted: the helper keeps them on this build, the display did before
---@return integer?
local function countHintSwaps()
  local scene = findPuzzleGameScene()
  local display = scene and scene.puzzleHelpDisplay
  if not display then
    return nil
  end
  local positions = (display.hintHelper and display.hintHelper.playerSwapPositions) or display.playerSwapPositions
  return positions and #positions
end

---@return string
local function formatReadout()
  local stack = findEngineStack()
  if not stack then
    return ""
  end
  local text = string.format("cursor row %d column %d   |   swaps the stack made: %d   |   swaps the hints counted: %s",
    stack.cur_row, stack.cur_col, stack.swapCount, tostring(countHintSwaps()))
  local scene = gameState.getTopScene()
  if scene.match.ended then
    text = text .. "   |   " .. (scene.text == loc("pl_you_win") and "PUZZLE SOLVED" or "PUZZLE FAILED")
  end
  return text
end

-- Starts the puzzle from the menu by its set's index path; set entries are labeled with localized names
---@param bot ScriptBot
---@param setName string
---@param puzzleIndex integer
local function startPuzzle(bot, setName, puzzleIndex)
  local menu = gameState.getTopScene()
  local indices = puzzleSetPath.getSetIndices(menu.rootPuzzleSet, setName)
  menu.currentPuzzleSetIndices = indices
  menu:startGame(menu.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(menu.rootPuzzleSet, indices, puzzleIndex))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
end

---@param bot ScriptBot
---@param frames integer
local function waitForStillCursor(bot, frames)
  local last, still = nil, 0
  for _ = 1, frames do
    bot:wait(1)
    local stack = findEngineStack()
    local position = stack and (stack.cur_row .. "," .. stack.cur_col)
    if position == last then
      still = still + 1
      if still >= STILL_FRAMES then
        return
      end
    else
      last, still = position, 0
    end
  end
end

---@param stack Stack
---@return string
local function describeCursor(stack)
  return "row " .. stack.cur_row .. " column " .. stack.cur_col
end

---@param bot ScriptBot
---@param film table
---@param keys table
---@param index integer the hint's number
---@param expected {row: integer, column: integer}?
local function pressHintKey(bot, film, keys, index, expected)
  local target = expected and (" - the solution's swap " .. index .. " is on row " .. expected.row .. " column " .. expected.column) or ""
  film.caption = "Pressing the hint key" .. target
  bot:press(keys.tauntDown, 2)
  waitForStillCursor(bot, HINT_FRAMES)
  local stack = findEngineStack()
  if not stack then
    return
  end
  local verdict = ""
  if expected then
    local right = stack.cur_row == expected.row and stack.cur_col == expected.column
    verdict = right and "  -  RIGHT CELL"
      or ("  -  WRONG CELL, the solution swaps on row " .. expected.row .. " column " .. expected.column)
  end
  film.caption = "Hint " .. index .. " put the cursor on " .. describeCursor(stack) .. verdict
  bot:log(film.caption)
  bot:wait(LOOK_FRAMES)
end

---@param bot ScriptBot
---@param film table
---@param keys table
local function swap(bot, film, keys)
  local stack = findEngineStack()
  if not stack or gameState.getTopScene().match.ended then
    return
  end
  film.caption = "Pressing swap on " .. describeCursor(stack)
  bot:press(keys.swap, 2)
  bot:wait(SWAP_FRAMES)
end

---@param bot ScriptBot
---@param film table
local function waitForEnd(bot, film)
  local ended = bot:waitForState(function()
    local scene = findPuzzleGameScene()
    return scene == nil or scene.match.ended
  end, END_FRAMES)
  local scene = findPuzzleGameScene()
  local solved = ended and scene and scene.text == loc("pl_you_win")
  film.caption = solved and "The puzzle is solved" or "The puzzle was not solved"
  bot:log(film.caption .. ": " .. bot:summarizeState())
  bot:wait(90)
end

---@param bot ScriptBot
---@param film table
---@param keys table
---@param swaps {row: integer, column: integer}[]
---@param first integer the first hint's number
local function followHints(bot, film, keys, swaps, first)
  for index = first, #swaps do
    local scene = findPuzzleGameScene()
    if not scene or scene.match.ended then
      return
    end
    pressHintKey(bot, film, keys, index, swaps[index])
    swap(bot, film, keys)
  end
end

-- Walks the cursor to a cell one key press at a time, as a player would without a hint
---@param bot ScriptBot
---@param film table
---@param keys table
---@param target {row: integer, column: integer}
local function moveCursorTo(bot, film, keys, target)
  film.caption = "Moving the cursor by hand to row " .. target.row .. " column " .. target.column
  for _ = 1, 24 do
    local stack = findEngineStack()
    if not stack or (stack.cur_row == target.row and stack.cur_col == target.column) then
      break
    end
    local key = (stack.cur_row > target.row and keys.down) or (stack.cur_row < target.row and keys.up)
      or (stack.cur_col > target.column and keys.left) or keys.right
    bot:press(key, 2)
    bot:wait(10)
  end
  bot:wait(20)
end

---@param bot ScriptBot
---@param film table
---@param keys table
local function pressRefusedSwap(bot, film, keys)
  local stack = findEngineStack()
  if not stack then
    return
  end
  film.caption = "Moving the cursor up to two empty cells"
  for _ = 1, 12 do
    local left, right = stack.panels[stack.cur_row][stack.cur_col], stack.panels[stack.cur_row][stack.cur_col + 1]
    if left.color == 0 and right.color == 0 then
      break
    end
    bot:press(keys.up, 2)
    bot:wait(10)
  end
  bot:wait(20)
  film.caption = "Pressing swap on two empty cells at " .. describeCursor(stack) .. ": the stack refuses it"
  bot:press(keys.swap, 2)
  bot:wait(LOOK_FRAMES * 2)
end

-- The canvas position of a cell's center on the player's stack, as TouchInputDetector reads it: rows count up
-- from the bottom edge shifted by the stack's displacement
---@param row integer
---@param column integer
---@return number, number
local function getCellCenter(row, column)
  local playerStack = gameState.getTopScene().playerStack
  local scale = playerStack.gfxScale
  local left = playerStack.panelOriginX * scale
  local bottom = (playerStack.panelOriginY + playerStack.engine.height * 16) * scale
  return left + (column - 0.5) * 16 * scale, bottom - (row + 0.5) * 16 * scale + playerStack.engine.displacement * scale
end

---@param bot ScriptBot
---@param film table
local function claimTouch(bot, film)
  local overlay = bot:waitForState(function(state)
    return state.overlayActive == true
  end, 60)
  if not overlay then
    bot:fail("the input device overlay did not open: " .. bot:summarizeState())
  end
  local slot = gameState.getTopScene().inputDeviceOverlay.playerSlots[1]
  film.caption = "Claiming the player with a touch: holding a finger on the player's slot"
  mouse.moveFingerTo(bot, mouse.getCenter(slot))
  mouse.sendFingerDown(bot)
  bot:wait(TOUCH_CLAIM_FRAMES)
  mouse.sendFingerUp(bot)
  mouse.moveFingerTo(bot, 0, 0)
  bot:waitForState(function(state)
    return state.overlayActive ~= true
  end, 120)
  local player = gameState.getBattleRoom().players[1]
  bot:log("the player's input method is " .. tostring(player.settings.inputMethod))
  if player.settings.inputMethod ~= "touch" then
    bot:fail("touch was not claimed: " .. bot:summarizeState())
  end
end

---@param bot ScriptBot
---@param film table
---@param swaps {row: integer, column: integer}[]
local function performTouchSwaps(bot, film, swaps)
  for index, target in ipairs(swaps) do
    local scene = findPuzzleGameScene()
    if not scene or scene.match.ended then
      return
    end
    film.caption = "Touch " .. index .. ": dragging the panel on row " .. target.row .. " column " .. target.column .. " one column right"
    mouse.moveFingerTo(bot, getCellCenter(target.row, target.column))
    mouse.sendFingerDown(bot)
    bot:wait(TOUCH_STEP_FRAMES)
    local x, y = getCellCenter(target.row, target.column + 1)
    for step = 1, TOUCH_STEP_FRAMES do
      local startX = getCellCenter(target.row, target.column)
      mouse.moveFingerTo(bot, startX + (x - startX) * step / TOUCH_STEP_FRAMES, y)
    end
    bot:wait(TOUCH_STEP_FRAMES)
    mouse.sendFingerUp(bot)
    mouse.moveFingerTo(bot, 0, 0)
    bot:wait(SWAP_FRAMES)
    bot:log("after touch " .. index .. ": " .. formatReadout())
  end
end

return function(bot)
  local out = bot:getArg("out")
  if not out or out:sub(1, 1) ~= "/" then
    bot:fail("--out must be an absolute directory")
  end
  local scenario = bot:getArg("scenario", "follow")
  local setName = bot:getArg("set", "puzzle_set_name_classic_set_2")
  local puzzleIndex = assert(tonumber(bot:getArg("puzzle", "2")), "--puzzle must be a number")
  local title = bot:getArg("title", setName .. " #" .. puzzleIndex)
  local swaps = parseSwaps(bot:getArg("expect", ""))
  local level = bot:getArg("level")
  diskFiles.makeDirectory(out)
  local tsv = assert(io.open(out .. "/frames.tsv", "w"))

  local film = {recording = false, frame = 0, caption = ""}
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    bot:takeShot(string.format("%s/%05d.png", out, film.frame))
    tsv:write(film.frame, "\t", film.caption, "\t", formatReadout(), "\n")
    -- each shot leaves an 8 MB image the collector cannot see the size of, enough to fill memory in a minute
    if film.frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)

  if level then
    config.puzzle_level = tonumber(level)
    GAME.localPlayer:setLevel(tonumber(level))
  end
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  if scenario == "touch" then
    mouse.useFinger()
    film.recording = true
    claimTouch(bot, film)
  else
    menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  end
  startPuzzle(bot, setName, puzzleIndex)
  film.recording = true
  film.caption = title .. ", level " .. tostring(GAME.localPlayer.settings.level)
  bot:wait(90)

  if scenario == "touch" then
    performTouchSwaps(bot, film, swaps)
    mouse.restoreMouse()
  else
    local keys = menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]
    if scenario == "refused" then
      moveCursorTo(bot, film, keys, swaps[1])
      swap(bot, film, keys)
      pressRefusedSwap(bot, film, keys)
      followHints(bot, film, keys, swaps, 2)
    else
      followHints(bot, film, keys, swaps, 1)
    end
  end
  waitForEnd(bot, film)
  film.recording = false
  tsv:close()
  bot:log("filmed " .. film.frame .. " frames into " .. out)
  bot:quit()
end
