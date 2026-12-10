--- Make a x2 chain or a +4 combo in Vs Self, abort the match and check the achievement unlocked
--- Plays every swap of the board the match starts with headlessly, picks one that makes a x2 chain or a +4,
--- walks the cursor there with the player's keys and swaps, aborts from the pause menu, then checks the
--- game logged the unlock, saved it to achievements.json in the save directory and showed its notification.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local Puzzle = require("common.engine.Puzzle")
local LevelPresets = require("common.data.LevelPresets")
local KeyDataEncoding = require("common.data.KeyDataEncoding")
local StackReplayTestingUtils = require("common.tests.engine.StackReplayTestingUtils")
local AchievementChainDetector = require("client.src.achievements.detectors.AchievementChainDetector")
local AchievementComboDetector = require("client.src.achievements.detectors.AchievementComboDetector")
local json = require("common.lib.dkjson")
local notifications = require("tools.panelAttackControlRuntime.scripts.lib.notifications")

-- the trial match is a moves puzzle that settles well inside this
local TRIAL_FRAMES = 400
local RAISE_ATTEMPTS = 6
local MATCH_ATTEMPTS = 5

---@return Stack
local function getEngineStack()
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
  local chains, combos = AchievementChainDetector(stack), AchievementComboDetector(stack)
  while not match:hasEnded() and stack.clock < TRIAL_FRAMES do
    match:run()
  end
  return chains.values.bestChain, combos.values.bestCombo
end

-- Finds a swap on the player's board that makes a x2 chain or a +4 and returns its left panel, the row it unlocks and
-- the board it was found on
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
          return left, chain >= 2 and "x2-chain" or "4-combo", boardString
        end
      end
    end
  end
  return nil
end

local function findPanelPosition(stack, panel)
  for row = 1, stack.height do
    for column = 1, stack.width do
      if stack.panels[row][column] == panel then
        return row, column
      end
    end
  end
end

-- Walks the cursor onto the panel, following it if the stack rises meanwhile, and swaps
-- Returns false without swapping if a new row came in, since the search's board is then not the board any more
local function swapAt(bot, stack, panel, keys, boardString)
  for _ = 1, 30 do
    local row, column = findPanelPosition(stack, panel)
    if stack.cur_row == row and stack.cur_col == column then
      if Puzzle.toPuzzleString(stack.panels) ~= boardString then
        return false
      end
      bot:tap(keys.swap, 4)
      return true
    end
    local key = (stack.cur_row < row and keys.up) or (stack.cur_row > row and keys.down) or
                (stack.cur_col < column and keys.right) or keys.left
    bot:tap(key, 4)
  end
  bot:fail("the cursor never reached the swap: " .. bot:summarizeState())
end

-- Starts a Vs Self match and looks for an unlocking swap, raising new rows in while its board has none
-- Returns the player's stack and, when one was found, the swap's left panel, the row it unlocks and the board searched
local function startMatchWithUnlockingSwap(bot)
  menus.startMatch(bot, "CharacterSelectVsSelfScene", "VsSelfGameScene")
  local stack = getEngineStack()
  if not bot:waitForState(function()
    return stack.stopWatchIsRunning
  end, 600) then
    bot:fail("the countdown never ended: " .. bot:summarizeState())
  end

  local panel, expectedId, board = findUnlockingSwap(bot, stack)
  for _ = 1, RAISE_ATTEMPTS do
    if panel then
      break
    end
    bot:press(menus.PLAYER_KEYS[1].raise, 20)
    bot:wait(10)
    panel, expectedId, board = findUnlockingSwap(bot, stack)
  end
  return stack, panel, expectedId, board
end

return function(bot)
  love.filesystem.remove("achievements.json")
  -- rows unlocked by earlier runs in this profile were loaded at startup and would not be announced again
  GAME.achievements.progress.unlocked = {}
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_vs", "CharacterSelectVsSelfScene")
  menus.claimDevices(bot, {"z"})
  menus.moveCursorTo(bot, "levelSelection", "left")
  menus.adjustSelection(bot, "left", 9)
  bot:log("level " .. tostring(bot:getState().level))

  -- the board is random, so a match whose board has no such swap is aborted and another started
  local stack, panel, expectedId, board
  for attempt = 1, MATCH_ATTEMPTS do
    stack, panel, expectedId, board = startMatchWithUnlockingSwap(bot)
    if panel then
      break
    end
    bot:log("match " .. attempt .. " had no unlocking swap, starting another")
    -- raising may already have topped the match out, which returns to character select by itself
    if bot:getState().scene == "VsSelfGameScene" and not bot:getState().matchEnded then
      menus.abortMatch(bot, "CharacterSelectVsSelfScene")
    else
      bot:waitForScene("CharacterSelectVsSelfScene", 600)
    end
    love.filesystem.remove("achievements.json")
  end
  if not panel then
    bot:fail("no swap made a x2 chain or a +4 in " .. MATCH_ATTEMPTS .. " matches")
  end
  -- the stack keeps rising, so a swap whose board changed on the way is searched for again
  local swapped = false
  for _ = 1, MATCH_ATTEMPTS do
    swapped = swapAt(bot, stack, panel, menus.PLAYER_KEYS[1], board)
    if swapped then
      break
    end
    bot:log("a new row came in before the swap, searching again")
    panel, expectedId, board = findUnlockingSwap(bot, stack)
    if not panel then
      bot:fail("the new row left no unlocking swap")
    end
  end
  if not swapped then
    bot:fail("the board kept changing before the swap")
  end
  bot:wait(150)
  bot:takeShot("after-swap")
  bot:log("best chain so far " .. tostring(stack.chain_counter) .. ", " .. bot:summarizeState())

  local unlocked = love.filesystem.read("achievements.json")
  if unlocked then
    bot:fail("achievements.json was written before the match ended: " .. unlocked)
  end

  menus.abortMatch(bot, "CharacterSelectVsSelfScene")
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

  local expectedText = GAME.achievements.catalog:getRow(expectedId).text
  local shown
  bot:waitForState(function()
    for _, notification in ipairs(GAME.notificationCenter.notifications) do
      if notification.label.text == expectedText and notifications.slideOffsetOf(notification) == 0 then
        shown = notification
        return true
      end
    end
    return false
  end, 120)
  if not shown then
    bot:fail("no notification for " .. expectedId .. " slid in")
  end
  if not shown.icon then
    bot:fail("the notification for " .. expectedId .. " has no icon")
  end
  bot:log("notification: " .. shown.label.text .. ", with its icon")
  bot:takeShot("character-select-after-abort")
  bot:quit()
end
