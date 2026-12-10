--- Play a garbage board as a puzzle and check the garbage achievement it earns unlocked when the puzzle ended
--- Writes a one puzzle set to the profile's puzzles folder, opens it from the Puzzle menu, walks the cursor to the
--- board's swap with the player's keys and swaps, then checks the game saved the unlock to achievements.json only
--- once the result showed, and that the achievement a board stops short of was not unlocked.
--- @arg board chain (a chain off garbage, the default), secondTier, thirdTier, twoHeights (one garbage clear whose panels
--- land at two heights), threeHeights or sameHeight (its panels land together, one link)
local json = require("common.lib.dkjson")
local achievements = require("tools.panelAttackControlRuntime.scripts.lib.achievements")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")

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

return function(bot)
  local boardName = bot:getArg("board") or "chain"
  local board = BOARDS[boardName]
  if not board then
    bot:fail("no board " .. boardName)
  end
  achievements.forgetUnlocks()
  writePuzzleSet(board)

  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.getClaimedKeys(bot)
  menus.chooseEntry(bot, SET_NAME)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:wait(60)
  bot:takeShot(boardName .. "-start")

  puzzleGames.movePuzzleCursorTo(bot, keys, board.swap.row, board.swap.column)
  bot:tap(keys.swap, 4)
  bot:wait(40)
  bot:takeShot(boardName .. "-clearing")
  if achievements.readSavedUnlocks()[board.achievement] then
    bot:fail(board.achievement .. " was saved before the puzzle ended")
  end

  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 900) then
    bot:fail("the puzzle never ended: " .. bot:summarizeState())
  end
  bot:takeShot(boardName .. "-result")
  bot:log("result " .. tostring(bot:getState().resultText) .. ", unlocked: "
          .. achievements.listUnlockedIds(achievements.readSavedUnlocks()))
  if not achievements.readSavedUnlocks()[board.achievement] then
    bot:fail(board.achievement .. " was not unlocked")
  end
  if board.withheld and achievements.readSavedUnlocks()[board.withheld] then
    bot:fail(board.withheld .. " was unlocked")
  end
  bot:quit()
end
