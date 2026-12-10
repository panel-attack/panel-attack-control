--- Play a frame trick board as a puzzle and check that its achievement, and no other frame trick, unlocked when it ended
--- Writes a one puzzle set to the profile's puzzles folder, opens it from the Puzzle menu at level 10, the level the plans'
--- waits are timed for, and plays the board's plan with
--- the player's keys, each press timed by the stack's clock, then checks the game saved the trick's unlock to
--- achievements.json only once the result showed, and that no other frame trick was unlocked. The log names the clock
--- of every swap, to compare with the plan.
--- @arg board verticalInsert (the default), horizontalInsert, slide, holeSlide (the horizontal insert's board with the
--- panel swapped into the bottom of the hole), stealth, catch, groundedCatch, tornado or shogun
local json = require("common.lib.dkjson")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local SET_NAME = "Achievement Frame Trick Check"
-- the plans' waits are timed to this level's pop and hover times
local PUZZLE_LEVEL = 10

local FRAME_TRICKS = {
  "perform-a-vertical-insert", "perform-a-horizontal-insert", "perform-a-stealth", "perform-a-catch",
  "perform-a-grounded-catch", "perform-a-slide", "perform-a-shogun", "perform-a-tornado",
}

-- plans as in filmBoard: wN waits N frames, s swaps, u d l r move the cursor, and r+s presses both on one frame
local BOARDS = {
  verticalInsert = {
    stack = "001000" .. "003000" .. "003000" .. "019300" .. "991900",
    cursor = {row = 2, column = 3},
    plan = "w2 s w2 l w62 s",
    achievements = {"perform-a-vertical-insert"},
  },
  horizontalInsert = {
    stack = "000100" .. "999399" .. "913199" .. "999399" .. "999999",
    cursor = {row = 3, column = 3},
    plan = "w2 s w2 r w63 s",
    achievements = {"perform-a-horizontal-insert"},
  },
  holeSlide = {
    stack = "000100" .. "999399" .. "913199" .. "999399" .. "999999",
    cursor = {row = 3, column = 3},
    plan = "w2 s w2 r w2 d w60 s",
    achievements = {"perform-a-slide"},
  },
  slide = {
    stack = "100000" .. "930000" .. "311000" .. "399000",
    cursor = {row = 3, column = 1},
    plan = "w2 s w2 d w2 d w63 s",
    achievements = {"perform-a-slide"},
  },
  stealth = {
    stack = "010000" .. "010000" .. "199999",
    cursor = {row = 1, column = 1},
    plan = "w2 s w1 r+s",
    achievements = {"perform-a-stealth"},
  },
  catch = {
    stack = "000100" .. "000300" .. "110300" .. "999930",
    cursor = {row = 1, column = 4},
    plan = "w2 s w2 u w2 l w64 s",
    achievements = {"perform-a-catch"},
  },
  groundedCatch = {
    stack = "000100" .. "000930" .. "000390" .. "110399",
    cursor = {row = 3, column = 4},
    plan = "w2 s w2 d w2 d w2 l w63 s",
    achievements = {"perform-a-grounded-catch"},
  },
  tornado = {
    stack = "001000" .. "003000" .. "093100" .. "019300",
    cursor = {row = 1, column = 3},
    plan = "w2 s w2 l w60 s u r s",
    achievements = {"perform-a-tornado", "perform-a-vertical-insert"},
  },
  shogun = {
    stack = "000200" .. "[====]" .. "919099" .. "122099" .. "199099" .. "999999",
    cursor = {row = 4, column = 1},
    plan = "w2 s",
    achievements = {"perform-a-shogun"},
  },
}

-- Turns the plan into the presses it makes, each the keys pressed together and the stack clock to press them on
---@param plan string
---@return {clock: integer, buttons: string[]}[] presses
---@return integer swaps
local function toPresses(plan)
  local presses, clock, swaps = {}, 0, 0
  for token in plan:gmatch("%S+") do
    local waits = token:match("^w(%d+)$")
    if waits then
      clock = clock + tonumber(waits)
    else
      local buttons = {}
      for button in token:gmatch("[^+]+") do
        buttons[#buttons + 1] = button
        if button == "s" then
          swaps = swaps + 1
        end
      end
      presses[#presses + 1] = {clock = clock, buttons = buttons}
      clock = clock + 1
    end
  end
  return presses, swaps
end

-- Writes the puzzle set holding the board's one puzzle
---@param board table
---@param swaps integer
local function writePuzzleSet(board, swaps)
  local puzzle = {
    ["Puzzle Type"] = "moves",
    ["StartTiming"] = "Immediately",
    ["Moves"] = swaps,
    ["Stack"] = board.stack,
    ["CursorStartLeft"] = {Row = board.cursor.row, Column = board.cursor.column},
  }
  local file = {["Version"] = 3, ["Puzzle Sets"] = {{["Set Name"] = SET_NAME, ["Puzzles"] = {puzzle}}}}
  love.filesystem.createDirectory("puzzles")
  love.filesystem.write("puzzles/AchievementFrameTrickCheck.json", json.encode(file))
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

---@return Stack?
local function getEngineStack()
  local scenes = GAME.navigationStack.scenes
  local match = scenes[#scenes].match
  return match and match.stacks[1] and match.stacks[1].engine
end

-- Presses each of the plan's keys for one frame, on the frame before the stack reads input for its clock
---@param bot ScriptBot
---@param keys table
---@param stack Stack
---@param presses {clock: integer, buttons: string[]}[]
local function playPresses(bot, keys, stack, presses)
  local keyFor = {s = keys.swap, u = keys.up, d = keys.down, l = keys.left, r = keys.right}
  for _, press in ipairs(presses) do
    while stack.clock < press.clock do
      bot:wait(1)
    end
    if stack.clock > press.clock then
      bot:fail("the press for clock " .. press.clock .. " came late, at clock " .. stack.clock)
    end
    for _, button in ipairs(press.buttons) do
      bot:sendKeyDown(keyFor[button])
    end
    bot:wait(1)
    for _, button in ipairs(press.buttons) do
      bot:sendKeyUp(keyFor[button])
    end
  end
end

-- Moves the Puzzle menu's level slider to PUZZLE_LEVEL, as a player would
---@param bot ScriptBot
---@param keys table the keys of the keyboard the slider reads
local function choosePuzzleLevel(bot, keys)
  if not bot:selectEntry("level", {exact = true}) then
    bot:fail("no level entry in " .. tostring(bot:getSceneName()) .. ", highlighted: " .. tostring(bot:getSelectedEntryLabel()))
  end
  for _ = 1, 11 do
    local level = bot:getConfig("puzzle_level")
    if level == PUZZLE_LEVEL then
      return
    end
    bot:tap(level < PUZZLE_LEVEL and keys.right or keys.left, 15)
  end
  bot:fail("the puzzle level stayed " .. tostring(bot:getConfig("puzzle_level")) .. " instead of " .. PUZZLE_LEVEL)
end

---@return table<string, boolean> unlocked
local function readSavedUnlocks()
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}") or {}
  return saved.unlocked or {}
end

return function(bot)
  local boardName = bot:getArg("board") or "verticalInsert"
  local board = BOARDS[boardName]
  if not board then
    bot:fail("no board " .. boardName)
  end
  local presses, swaps = toPresses(board.plan)
  -- the game read achievements.json at boot, so earlier runs' unlocks are forgotten in memory too
  love.filesystem.remove("achievements.json")
  GAME.achievements.progress.unlocked = {}
  writePuzzleSet(board, swaps)

  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = getClaimedKeys(bot)
  menus.chooseEntry(bot, SET_NAME)
  -- the set's level slider only reads the Left and Right of a keyboard no player holds
  choosePuzzleLevel(bot, menus.PLAYER_KEYS[3 - menus.getClaimedKeyboardIndex(bot)])
  menus.chooseEntry(bot, loc("start"), true)
  -- waiting for the scene's name returned as late as clock 10, past a plan's first press, so wait for the stack itself
  bot:waitForState(function() return getEngineStack() ~= nil end, menus.SCENE_FRAMES)
  local stack = getEngineStack()
  bot:log("puzzle stack found at clock " .. tostring(stack and stack.clock) .. " in " .. tostring(bot:getSceneName()))
  if not stack then
    bot:fail("the puzzle has no stack: " .. bot:summarizeState())
    return
  end
  local swapClocks = {}
  stack:connectSignal("panelsSwapped", swapClocks, function()
    swapClocks[#swapClocks + 1] = tostring(stack.clock)
  end)

  playPresses(bot, keys, stack, presses)
  bot:takeShot(boardName .. "-played")
  bot:log("swaps at clocks " .. table.concat(swapClocks, ", ") .. " after the plan")
  if readSavedUnlocks()[board.achievements[1]] then
    bot:fail(board.achievements[1] .. " was saved before the puzzle ended")
  end

  if not bot:waitForState(function(state)
    return state.resultText ~= nil
  end, 900) then
    bot:fail("the puzzle never ended: " .. bot:summarizeState())
  end
  bot:takeShot(boardName .. "-result")
  local unlocked = readSavedUnlocks()
  local ids = {}
  for id in pairs(unlocked) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("swaps at clocks " .. table.concat(swapClocks, ", ") .. "; result " .. tostring(bot:getState().resultText)
          .. ", unlocked: " .. table.concat(ids, ", "))
  local expected = {}
  for _, id in ipairs(board.achievements) do
    expected[id] = true
    if not unlocked[id] then
      bot:fail(id .. " was not unlocked")
    end
  end
  for _, id in ipairs(FRAME_TRICKS) do
    if unlocked[id] and not expected[id] then
      bot:fail(id .. " was unlocked")
    end
  end
  bot:quit()
end
