--- Play a garbage board as a puzzle and check the garbage achievement it earns unlocked when the puzzle ended
--- Writes a one puzzle set to the profile's puzzles folder, opens it from the Puzzle menu, walks the cursor to the
--- board's swap with the player's keys and swaps, then checks the game saved the unlock to achievements.json only
--- once the result showed, and that the achievement a board stops short of was not unlocked.
--- @arg board chain (a chain off garbage, the default), secondTier, thirdTier, twoHeights (one garbage clear whose panels
--- land at two heights), threeHeights or sameHeight (its panels land together, one link)
local json = require("common.lib.dkjson")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local SET_NAME = "Achievement Garbage Check"

local BOARDS = {
  chain = {
    stack = "[====]" .. "112144",
    garbagePanelBuffer = "522366",
    swap = {row = 1, column = 3},
    achievement = "chain-off-of-garbage",
  },
  secondTier = {
    stack = "[====]" .. "112100" .. "345345" .. "[====]",
    swap = {row = 3, column = 3},
    achievement = "clear-garbage-using-panels-on-the-2nd-tier",
  },
  thirdTier = {
    stack = "[====]" .. "112100" .. "234234" .. "[====]" .. "345345" .. "[====]",
    swap = {row = 5, column = 3},
    achievement = "clear-garbage-using-panels-on-the-3rd-tier",
  },
  twoHeights = {
    stack = "330300" .. "[====]" .. "011450" .. "456560" .. "564220" .. "645645",
    garbagePanelBuffer = "134342",
    swap = {row = 6, column = 3},
    achievement = "add-two-chains-from-garbage-at-once",
    withheld = "add-three-chains-from-garbage-at-once",
  },
  threeHeights = {
    stack = "440400" .. "[====]" .. "011050" .. "522060" .. "656330" .. "565656",
    garbagePanelBuffer = "146243",
    swap = {row = 6, column = 3},
    achievement = "add-three-chains-from-garbage-at-once",
  },
  sameHeight = {
    stack = "330300" .. "[====]" .. "011220" .. "456564" .. "564565" .. "645645",
    garbagePanelBuffer = "134342",
    swap = {row = 6, column = 3},
    achievement = "chain-off-of-garbage",
    withheld = "add-two-chains-from-garbage-at-once",
  },
}

-- Writes the puzzle set holding the board's one puzzle, which starts the cursor away from the swap
---@param board table
local function writePuzzleSet(board)
  local puzzle = {
    ["Puzzle Type"] = "moves",
    ["StartTiming"] = "Immediately",
    ["Moves"] = 1,
    ["Stack"] = board.stack,
    ["GarbagePanelBuffer"] = board.garbagePanelBuffer,
    ["CursorStartLeft"] = {Row = 1, Column = 5},
  }
  local file = {["Version"] = 3, ["Puzzle Sets"] = {{["Set Name"] = SET_NAME, ["Puzzles"] = {puzzle}}}}
  love.filesystem.createDirectory("puzzles")
  love.filesystem.write("puzzles/AchievementGarbageCheck.json", json.encode(file))
end

-- Which keyboard configuration the puzzle's player holds
---@param bot ScriptBot
---@return table keys
local function getClaimedKeys(bot)
  local player = GAME.battleRoom and GAME.battleRoom.players[1]
  for index, configuration in ipairs(GAME.input.inputConfigurations) do
    if player and player.inputConfiguration == configuration and index <= #menus.PLAYER_KEYS then
      return menus.PLAYER_KEYS[index]
    end
  end
  bot:fail("the puzzle player holds no keyboard configuration: " .. bot:summarizeState())
  return menus.PLAYER_KEYS[1]
end

-- Moves the puzzle cursor until its left half is on the row and column
---@param bot ScriptBot
---@param keys table
---@param row integer
---@param column integer
local function movePuzzleCursorTo(bot, keys, row, column)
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

---@return table<string, boolean> unlocked
local function readSavedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

return function(bot)
  local boardName = bot:getArg("board") or "chain"
  local board = BOARDS[boardName]
  if not board then
    bot:fail("no board " .. boardName)
  end
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}
  writePuzzleSet(board)

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = getClaimedKeys(bot)
  menus.chooseEntry(bot, SET_NAME)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  bot:takeShot(boardName .. "-start")

  movePuzzleCursorTo(bot, keys, board.swap.row, board.swap.column)
  bot:tap(keys.swap, 4)
  bot:wait(40)
  bot:takeShot(boardName .. "-clearing")
  if readSavedUnlocks()[board.achievement] then
    bot:fail(board.achievement .. " was saved before the puzzle ended")
  end

  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 900) then
    bot:fail("the puzzle never ended: " .. bot:summarizeState())
  end
  bot:takeShot(boardName .. "-result")
  local ids = {}
  for id in pairs(readSavedUnlocks()) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("result " .. tostring(bot:getState().resultText) .. ", unlocked: " .. table.concat(ids, ", "))
  if not readSavedUnlocks()[board.achievement] then
    bot:fail(board.achievement .. " was not unlocked")
  end
  if board.withheld and readSavedUnlocks()[board.withheld] then
    bot:fail(board.withheld .. " was unlocked")
  end
  bot:quit()
end
