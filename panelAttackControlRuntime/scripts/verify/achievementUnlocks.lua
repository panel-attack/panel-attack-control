--- Make a x2 chain or a +4 combo in Vs Self, abort the match and check the achievement unlocked
--- Plays every swap of the board the match starts with headlessly, picks one that makes a x2 chain or a +4,
--- walks the cursor there with the player's keys and swaps, aborts from the pause menu, then checks the
--- game logged the unlock and saved it to achievements.json in the save directory.
local menus = require("tools.panelAttackControlRuntime.scripts.verify.menus")
local Puzzle = require("common.engine.Puzzle")
local LevelPresets = require("common.data.LevelPresets")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local StackReplayTestingUtils = require("common.tests.engine.StackReplayTestingUtils")
local ChainDetector = require("client.src.achievements.detectors.ChainDetector")
local ComboDetector = require("client.src.achievements.detectors.ComboDetector")
local json = require("common.lib.dkjson")

-- the trial match is a moves puzzle that settles well inside this
local TRIAL_FRAMES = 400
local RAISE_ATTEMPTS = 6

---@return Stack
local function playerStack()
  local scenes = GAME.navigationStack.scenes
  return scenes[#scenes].match.stacks[1].engine
end

-- Plays the swap at row, column on a copy of the board and returns the longest chain and biggest combo it makes
local function trySwap(boardString, row, column)
  local puzzle = Puzzle({puzzleType = "moves", moves = 1, stack = boardString, cursorStartLeft = {row = row, column = column}})
  local match = StackReplayTestingUtils.createSinglePlayerMatch(puzzle:toGameMode(), puzzle:toPanelSource(), "controller",
                                                                LevelPresets.getModern(1))
  local stack = match.stacks[1]
  stack:receiveConfirmedInput("AA" .. KeyDataEncoding.swap .. string.rep(stack:idleInput(), TRIAL_FRAMES))
  local chains, combos = ChainDetector(stack), ComboDetector(stack)
  while not match:hasEnded() and stack.clock < TRIAL_FRAMES do
    match:run()
  end
  return chains.values.bestChain, combos.values.bestCombo
end

-- Finds a swap on the player's board that makes a x2 chain or a +4 and returns its left panel
local function findUnlockingSwap(bot, stack)
  local boardString = Puzzle.toPuzzleString(stack.panels)
  bot:log("board " .. boardString)
  for row = 1, stack.height - 1 do
    for column = 1, stack.width - 1 do
      local left, right = stack.panels[row][column], stack.panels[row][column + 1]
      if (left.color ~= 0 or right.color ~= 0) and left.state == "normal" and right.state == "normal" then
        local ok, chain, combo = pcall(trySwap, boardString, row, column)
        if not ok then
          bot:fail("trying the swap at row " .. row .. " column " .. column .. " failed: " .. tostring(chain))
        end
        if chain >= 2 or combo >= 4 then
          bot:log("swap at row " .. row .. " column " .. column .. " makes chain " .. chain .. " and combo " .. combo)
          return left, chain >= 2 and "x2-chain" or "4-combo"
        end
      end
    end
  end
  return nil
end

local function locate(stack, panel)
  for row = 1, stack.height do
    for column = 1, stack.width do
      if stack.panels[row][column] == panel then
        return row, column
      end
    end
  end
end

-- Walks the cursor onto the panel, following it if the stack rises meanwhile, and swaps
local function swapAt(bot, stack, panel, keys)
  for _ = 1, 30 do
    local row, column = locate(stack, panel)
    if stack.cur_row == row and stack.cur_col == column then
      bot:tap(keys.swap, 4)
      return
    end
    local key = (stack.cur_row < row and keys.up) or (stack.cur_row > row and keys.down) or
                (stack.cur_col < column and keys.right) or keys.left
    bot:tap(key, 4)
  end
  bot:fail("the cursor never reached the swap: " .. bot:stateSummary())
end

return function(bot)
  love.filesystem.remove("achievements.json")
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelf")
  menus.claimDevices(bot, {"z"})
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "left", 9)
  bot:log("level " .. tostring(bot:state().level))

  menus.startMatch(bot, "CharacterSelectVsSelf", "VsSelfGame")
  local stack = playerStack()
  if not bot:waitForState(function()
    return stack.stopWatchIsRunning
  end, 600) then
    bot:fail("the countdown never ended: " .. bot:stateSummary())
  end

  -- a board without such a swap gets a new row raised in until one has it
  local panel, expectedId = findUnlockingSwap(bot, stack)
  for _ = 1, RAISE_ATTEMPTS do
    if panel then
      break
    end
    bot:press(menus.PLAYER_KEYS[1].raise, 20)
    bot:wait(10)
    panel, expectedId = findUnlockingSwap(bot, stack)
  end
  if not panel then
    bot:fail("no swap made a x2 chain or a +4 after raising " .. RAISE_ATTEMPTS .. " times")
  end
  swapAt(bot, stack, panel, menus.PLAYER_KEYS[1])
  bot:wait(150)
  bot:shot("after-swap")
  bot:log("best chain so far " .. tostring(stack.chain_counter) .. ", " .. bot:stateSummary())

  local unlocked = love.filesystem.read("achievements.json")
  if unlocked then
    bot:fail("achievements.json was written before the match ended: " .. unlocked)
  end

  menus.abortMatch(bot, "CharacterSelectVsSelf")
  local saved = json.decode(love.filesystem.read("achievements.json") or "{}")
  local ids = {}
  for id in pairs(saved.unlocked or {}) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  bot:log("unlocked after abort: " .. table.concat(ids, ", "))
  if not (saved.unlocked and saved.unlocked[expectedId]) then
    bot:fail(expectedId .. " was not unlocked")
  end
  bot:shot("character-select-after-abort")
  bot:quit()
end
