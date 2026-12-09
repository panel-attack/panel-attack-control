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
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local sceneNames = require("tools.panelAttackControlRuntime.sceneNames")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")

local HINT_FRAMES = 60 * 8
local STILL_FRAMES = 20
local LOOK_FRAMES = 40
local SWAP_FRAMES = 50
local END_FRAMES = 60 * 6
local TOUCH_CLAIM_FRAMES = 90
local TOUCH_STEP_FRAMES = 8
local GARBAGE_FRAMES = 10

---@type {down: boolean, x: number, y: number}
local finger = {down = false, x = 0, y = 0}
local originalIsDown, originalGetPosition = love.mouse.isDown, love.mouse.getPosition

-- The window position GAME:transform_coordinates turns into this canvas position
---@param x number
---@param y number
---@return number, number
local function toWindow(x, y)
  return (x - GAME.globalCanvas:getWidth() / 2) * GAME.canvasXScale + GAME.canvasX,
         (y - GAME.globalCanvas:getHeight() / 2) * GAME.canvasYScale + GAME.canvasY
end

-- Lets the finger stand in for the mouse the touch detector polls, so the real one cannot interfere
local function useFinger()
  love.mouse.isDown = function(button)
    return button == 1 and finger.down
  end
  love.mouse.getPosition = function()
    return toWindow(finger.x, finger.y)
  end
end

local function releaseFinger()
  love.mouse.isDown, love.mouse.getPosition = originalIsDown, originalGetPosition
end

---@param bot ScriptBot
---@param x number canvas position
---@param y number
local function fingerTo(bot, x, y)
  finger.x, finger.y = x, y
  local windowX, windowY = toWindow(x, y)
  love.event.push("mousemoved", windowX, windowY, 0, 0, true)
  bot:wait(1)
end

---@param bot ScriptBot
local function fingerDown(bot)
  finger.down = true
  local windowX, windowY = toWindow(finger.x, finger.y)
  love.event.push("mousepressed", windowX, windowY, 1, true, 1)
  bot:wait(1)
end

---@param bot ScriptBot
local function fingerUp(bot)
  finger.down = false
  local windowX, windowY = toWindow(finger.x, finger.y)
  love.event.push("mousereleased", windowX, windowY, 1, true, 1)
  bot:wait(1)
end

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
local function puzzleGame()
  local scene = gameState.currentScene()
  if sceneNames.of(scene) == "PuzzleGameScene" then
    return scene
  end
end

---@return Stack?
local function engineStack()
  local scene = puzzleGame()
  return scene and scene.playerStack and scene.playerStack.engine
end

-- The swaps the hint system has counted: the helper keeps them on this build, the display did before
---@return integer?
local function countedSwaps()
  local display = puzzleGame() and puzzleGame().puzzleHelpDisplay
  if not display then
    return nil
  end
  local positions = (display.hintHelper and display.hintHelper.playerSwapPositions) or display.playerSwapPositions
  return positions and #positions
end

---@return string
local function readout()
  local stack = engineStack()
  if not stack then
    return ""
  end
  local text = string.format("cursor row %d column %d   |   swaps the stack made: %d   |   swaps the hints counted: %s",
    stack.cur_row, stack.cur_col, stack.swapCount, tostring(countedSwaps()))
  local scene = puzzleGame()
  if scene.match.ended then
    text = text .. "   |   " .. (scene.text == loc("pl_you_win") and "PUZZLE SOLVED" or "PUZZLE FAILED")
  end
  return text
end

-- Starts the puzzle from the menu by its set's index path; set entries are labelled with localized names
---@param bot ScriptBot
---@param setName string
---@param puzzleIndex integer
local function startPuzzle(bot, setName, puzzleIndex)
  local menu = gameState.currentScene()
  local indices = puzzleSetPath.indicesOf(menu.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no puzzle set named " .. setName)
  end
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
    local stack = engineStack()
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
local function cursorText(stack)
  return "row " .. stack.cur_row .. " column " .. stack.cur_col
end

---@param bot ScriptBot
---@param film table
---@param keys table
---@param index integer the hint's number
---@param expected {row: integer, column: integer}?
local function hint(bot, film, keys, index, expected)
  local target = expected and (" - the solution's swap " .. index .. " is on row " .. expected.row .. " column " .. expected.column) or ""
  film.caption = "Pressing the hint key" .. target
  bot:press(keys.tauntDown, 2)
  waitForStillCursor(bot, HINT_FRAMES)
  local stack = engineStack()
  if not stack then
    return
  end
  local verdict = ""
  if expected then
    local right = stack.cur_row == expected.row and stack.cur_col == expected.column
    verdict = right and "  -  RIGHT CELL" or ("  -  WRONG CELL, the solution swaps on row " .. expected.row .. " column " .. expected.column)
  end
  film.caption = "Hint " .. index .. " put the cursor on " .. cursorText(stack) .. verdict
  bot:log(film.caption)
  bot:wait(LOOK_FRAMES)
end

---@param bot ScriptBot
---@param film table
---@param keys table
local function swap(bot, film, keys)
  local stack = engineStack()
  if not stack or puzzleGame().match.ended then
    return
  end
  film.caption = "Pressing swap on " .. cursorText(stack)
  bot:press(keys.swap, 2)
  bot:wait(SWAP_FRAMES)
end

---@param bot ScriptBot
---@param film table
local function waitForEnd(bot, film)
  local ended = bot:waitForState(function()
    local scene = puzzleGame()
    return scene == nil or scene.match.ended
  end, END_FRAMES)
  local scene = puzzleGame()
  local solved = ended and scene and scene.text == loc("pl_you_win")
  film.caption = solved and "The puzzle is solved" or "The puzzle was not solved"
  bot:log(film.caption .. ": " .. bot:stateSummary())
  bot:wait(90)
end

---@param bot ScriptBot
---@param film table
---@param keys table
---@param swaps {row: integer, column: integer}[]
---@param first integer the first hint's number
local function followHints(bot, film, keys, swaps, first)
  for index = first, #swaps do
    if not puzzleGame() or puzzleGame().match.ended then
      return
    end
    hint(bot, film, keys, index, swaps[index])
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
    local stack = engineStack()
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
local function refusedSwap(bot, film, keys)
  local stack = engineStack()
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
  film.caption = "Pressing swap on two empty cells at " .. cursorText(stack) .. ": the stack refuses it"
  bot:press(keys.swap, 2)
  bot:wait(LOOK_FRAMES * 2)
end

-- The canvas position of a cell's centre on the player's stack, as TouchInputDetector reads it: rows count up
-- from the bottom edge shifted by the stack's displacement
---@param row integer
---@param column integer
---@return number, number
local function cellCentre(row, column)
  local playerStack = puzzleGame().playerStack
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
    bot:fail("the input device overlay did not open: " .. bot:stateSummary())
  end
  local slot = gameState.currentScene().inputDeviceOverlay.playerSlots[1]
  local x, y = slot:getScreenPos()
  film.caption = "Claiming the player with a touch: holding a finger on the player's slot"
  fingerTo(bot, x + slot.layoutRect.width / 2, y + slot.layoutRect.height / 2)
  fingerDown(bot)
  bot:wait(TOUCH_CLAIM_FRAMES)
  fingerUp(bot)
  fingerTo(bot, 0, 0)
  bot:waitForState(function(state)
    return state.overlayActive ~= true
  end, 120)
  local player = GAME.battleRoom.players[1]
  bot:log("the player's input method is " .. tostring(player.settings.inputMethod))
  if player.settings.inputMethod ~= "touch" then
    bot:fail("touch was not claimed: " .. bot:stateSummary())
  end
end

---@param bot ScriptBot
---@param film table
---@param swaps {row: integer, column: integer}[]
local function touchSwaps(bot, film, swaps)
  for index, target in ipairs(swaps) do
    if not puzzleGame() or puzzleGame().match.ended then
      return
    end
    film.caption = "Touch " .. index .. ": dragging the panel on row " .. target.row .. " column " .. target.column .. " one column right"
    fingerTo(bot, cellCentre(target.row, target.column))
    fingerDown(bot)
    bot:wait(TOUCH_STEP_FRAMES)
    local x, y = cellCentre(target.row, target.column + 1)
    for step = 1, TOUCH_STEP_FRAMES do
      local startX = cellCentre(target.row, target.column)
      fingerTo(bot, startX + (x - startX) * step / TOUCH_STEP_FRAMES, y)
    end
    bot:wait(TOUCH_STEP_FRAMES)
    fingerUp(bot)
    fingerTo(bot, 0, 0)
    bot:wait(SWAP_FRAMES)
    bot:log("after touch " .. index .. ": " .. readout())
  end
end

return function(bot)
  local out = bot:arg("out")
  if not out or out:sub(1, 1) ~= "/" then
    bot:fail("--out must be an absolute directory")
  end
  local scenario = bot:arg("scenario", "follow")
  local setName = bot:arg("set", "puzzle_set_name_classic_set_2")
  local puzzleIndex = tonumber(bot:arg("puzzle", "2"))
  local title = bot:arg("title", setName .. " #" .. puzzleIndex)
  local swaps = parseSwaps(bot:arg("expect", ""))
  local level = bot:arg("level")
  os.execute("mkdir -p '" .. out .. "'")
  local tsv = io.open(out .. "/frames.tsv", "w")

  local film = {recording = false, frame = 0, caption = ""}
  bot:watch(function()
    if not film.recording then
      return
    end
    film.frame = film.frame + 1
    bot:shot(string.format("%s/%05d.png", out, film.frame))
    tsv:write(film.frame, "\t", film.caption, "\t", readout(), "\n")
    -- each shot leaves an 8 MB image the collector cannot see the size of, enough to fill memory in a minute
    if film.frame % GARBAGE_FRAMES == 0 then
      collectgarbage("collect")
    end
  end)

  if level then
    config.puzzle_level = tonumber(level)
    GAME.localPlayer:setLevel(tonumber(level))
  end
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  if scenario == "touch" then
    useFinger()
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
    touchSwaps(bot, film, swaps)
    releaseFinger()
  else
    local keys = menus.PLAYER_KEYS[menus.claimedKeyboard(bot)]
    if scenario == "refused" then
      moveCursorTo(bot, film, keys, swaps[1])
      swap(bot, film, keys)
      refusedSwap(bot, film, keys)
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
