--- Play a combo goal puzzle and a repeated chain goal puzzle and photograph the goal box
--- Writes a puzzle set named "Goal Check" into the profile's puzzles folder: a ["+5"] puzzle on the five
--- combo board with a leftover, then a ["x2", "x2"] puzzle on two stacked two chain boards. Loses the
--- first by spending the combo's panels on a match of three, wins it, then makes the second's chains one
--- at a time, with a shot of the goal box at the start, half completed, won and lost, and once the winning card's
--- stamp has played out.
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local json = require("common.lib.dkjson")

local SET_NAME = "Goal Check"
local SET_PATH = "puzzles/goalCheck.json"
-- Rows top to bottom. The swap at row 1 column 3 makes an L of five 1s and leaves a 2, 3 and 4; the 1 at the top of the
-- column moved aside first turns it into a match of three that leaves two 1s, too few for a +5.
local COMBO_STACK = "001000" .. "001000" .. "112134"
-- Rows top to bottom. The swap at row 1 column 3 matches three 1s, the 2 above them drops between two 2s for a two chain,
-- and what falls after it lays the same board in 4s and 5s for a second swap at row 1 column 3.
local CHAINS_STACK = "005000" .. "005000" .. "442456" .. "112123"

-- Writes the goal puzzles into the profile's puzzles folder, where the puzzle menu reads them when it opens
local function writeGoalPuzzles()
  local set = {
    ["Version"] = 4,
    ["Puzzle Sets"] = {
      {
        ["Set Name"] = SET_NAME,
        ["Puzzles"] = {
          {["Puzzle Type"] = {"+5"}, ["StartTiming"] = "First Swap", ["Moves"] = 0, ["Stack"] = COMBO_STACK},
          {["Puzzle Type"] = {"x2", "x2"}, ["StartTiming"] = "First Swap", ["Moves"] = 0, ["Stack"] = CHAINS_STACK},
        },
      },
    },
  }
  love.filesystem.createDirectory("puzzles")
  assert(love.filesystem.write(SET_PATH, json.encode(set)))
end

-- The engine stack of the puzzle being played
---@return table?
local function engineStack()
  local match = gameState.currentMatch()
  local stack = match and match.stacks and match.stacks[1]

  return stack and stack.engine
end

-- Which keyboard configuration the puzzle's player holds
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

-- Moves the puzzle cursor until its left half is on the row and column
---@param bot ScriptBot
---@param keys table the player's keys
---@param row integer
---@param column integer
local function cursorTo(bot, keys, row, column)
  for _ = 1, 24 do
    local state = bot:state()
    if state.cursorRow == row and state.cursorColumn == column then
      return
    end
    if state.cursorRow ~= row then
      bot:tap(state.cursorRow > row and keys.down or keys.up, 6)
    else
      bot:tap(state.cursorColumn > column and keys.left or keys.right, 6)
    end
  end
  bot:fail("the puzzle cursor never reached row " .. row .. " column " .. column .. ": " .. bot:stateSummary())
end

-- Leaves the result screen with the player's own swap key and waits for the puzzle it offers
---@param bot ScriptBot
---@param keys table the player's keys
local function toOfferedPuzzle(bot, keys)
  -- the result screen ignores presses for its first second and only reads the player's own keys
  bot:wait(menus.RESULT_LOCK_FRAMES)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function(state)
    return state.scene == "PuzzleGame" and state.resultText == nil
  end, menus.SCENE_FRAMES) then
    bot:fail("no puzzle was offered after the result: " .. bot:stateSummary())
  end
  bot:wait(40)
end

return function(bot)
  writeGoalPuzzles()
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.PLAYER_KEYS[claimedKeyboard(bot)]

  menus.chooseEntry(bot, SET_NAME)
  menus.chooseEntry(bot, loc("start"), true)
  bot:waitForScene("PuzzleGame", menus.SCENE_FRAMES)
  bot:wait(60)
  bot:shot("combo-start")

  -- the top panel of the column goes aside, so the swap below matches three and leaves two
  cursorTo(bot, keys, 3, 3)
  bot:tap(keys.swap, 40)
  cursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_lose"), "combo-lost")
  bot:log("a match of three left the +5 out of reach and the puzzle was lost with no swap limit")
  toOfferedPuzzle(bot, keys)

  cursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_win"), "combo-won")
  bot:log("the +5 won the puzzle with a panel left on the board")
  toOfferedPuzzle(bot, keys)

  bot:shot("chains-start")
  cursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function()
    local stack = engineStack()
    return stack ~= nil and stack.tally.chains[2] == 1 and not stack:hasActivePanels()
  end, 900) then
    bot:fail("the first x2 chain was never counted: " .. bot:stateSummary())
  end
  if bot:state().resultText ~= nil then
    bot:fail("one x2 of the two asked for ended the puzzle: " .. bot:stateSummary())
  end
  -- mid pop, then once the pop has settled
  bot:wait(6)
  bot:shot("chains-half-pop")
  bot:wait(60)
  bot:shot("chains-half")

  cursorTo(bot, keys, 1, 3)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_win"), "chains-won")
  bot:log("the second x2 won the puzzle")
  -- the chain that wins also completes the last card, so its 0.4 second stamp plays out on the result screen
  bot:wait(30)
  bot:shot("chains-won-settled")
  love.filesystem.remove(SET_PATH)
  bot:quit()
end
