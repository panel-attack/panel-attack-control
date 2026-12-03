--- Play two of the missions' goal puzzles and photograph the goal box
--- Plays the +5 of the novice combos (#5): loses it with a match of three that leaves too few panels for the five, then wins
--- it with its recorded solution's swaps. Then plays the x2 and +5 of the intermediate pre-setup combo chains: loses it with
--- the x2 made and the +5 out of reach, which leaves half the goal box completed, then wins it with its solution, whose
--- second swap lands while the first match is still clearing. Plays at level 10, the level the solutions were recorded at.
local gameState = require("tools.panelAttackControlRuntime.scripts.session.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleSetPath = require("tools.panelAttackControlRuntime.scripts.puzzles.puzzleSetPath")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local Stack = require("common.engine.Stack")

local COMBO_SET = "puzzle_set_name_novice_combos"
local COMBO_PUZZLE = 5
local CHAIN_COMBO_SET = "puzzle_set_name_intermediate_pre_setup_combo_chains"
local SOLUTION_LEVEL = 10
-- frames from the pre-setup puzzle's first swap to its second in the recorded solution, at the solution's level
local CHAIN_COMBO_SECOND_SWAP_FRAMES = 70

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

-- Starts the puzzle of the named mission set from the puzzle menu, offering the set's later puzzles after it
---@param bot ScriptBot
---@param setName string
---@param puzzleIndex integer
local function startPuzzle(bot, setName, puzzleIndex)
  local menu = gameState.currentScene()
  local indices = puzzleSetPath.indicesOf(menu.rootPuzzleSet, setName)
  if not indices then
    bot:fail("no mission set named " .. setName)
  end
  menu:startGame(menu.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(menu.rootPuzzleSet, indices, puzzleIndex))
  bot:waitForScene("PuzzleGame", menus.SCENE_FRAMES)
  bot:wait(60)
end

-- Swaps at the row and column, then waits for the board to settle
---@param bot ScriptBot
---@param keys table the player's keys
---@param row integer
---@param column integer
local function swapAndSettle(bot, keys, row, column)
  cursorTo(bot, keys, row, column)
  bot:tap(keys.swap, 10)
  bot:waitForState(function()
    local stack = engineStack()
    return stack == nil or not stack:hasActivePanels()
  end, 600)
end

return function(bot)
  local puzzleLevel = config.puzzle_level
  config.puzzle_level = SOLUTION_LEVEL
  menus.toMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenu")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.PLAYER_KEYS[claimedKeyboard(bot)]

  startPuzzle(bot, COMBO_SET, COMBO_PUZZLE)
  bot:shot("combo-start")
  -- the 4 in the middle row moved under the 4 above and over the 4 below matches three, leaving two 4s
  swapAndSettle(bot, keys, 2, 3)
  cursorTo(bot, keys, 2, 4)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_lose"), "combo-lost")
  bot:log("a match of three left the +5 out of reach and the puzzle was lost with no swap limit")
  toOfferedPuzzle(bot, keys)

  for _, swap in ipairs({{3, 1}, {3, 2}, {2, 3}, {1, 4}}) do
    swapAndSettle(bot, keys, swap[1], swap[2])
  end
  cursorTo(bot, keys, 3, 3)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_win"), "combo-won")
  bot:log("the solution's five swaps made the +5 and won the puzzle")
  toOfferedPuzzle(bot, keys)
  menus.abortMatch(bot, "PuzzleMenu")

  startPuzzle(bot, CHAIN_COMBO_SET, 1)
  bot:shot("chain-combo-start")
  -- the 3 moved into the column of 3s clears them, and the 4 above drops between two 4s for an x2 of three, leaving two 4s
  cursorTo(bot, keys, 3, 3)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function()
    local stack = engineStack()
    return stack ~= nil and stack.tally.chains[2] == 1
  end, 900) then
    bot:fail("the x2 was never counted: " .. bot:stateSummary())
  end
  bot:wait(6)
  bot:shot("chain-combo-half-pop")
  menus.expectResult(bot, loc("pl_you_lose"), "chain-combo-half-lost")
  bot:log("the x2 alone completed half the goal box and left the +5 out of reach")
  toOfferedPuzzle(bot, keys)

  -- the engine clock of each swap the stack makes, to time the second swap from the first as the solution does
  local swapClocks = {}
  local swap = Stack.swap
  Stack.swap = function(stack, row, column)
    swapClocks[#swapClocks + 1] = stack.clock
    return swap(stack, row, column)
  end
  cursorTo(bot, keys, 3, 3)
  local pressClock = engineStack().clock
  bot:tap(keys.swap, 0)
  bot:waitForState(function()
    return #swapClocks == 1
  end, 60)
  local pressToSwapFrames = swapClocks[1] - pressClock
  cursorTo(bot, keys, 3, 2)
  local secondPressClock = swapClocks[1] + CHAIN_COMBO_SECOND_SWAP_FRAMES - pressToSwapFrames
  if not bot:waitForState(function()
    return engineStack().clock >= secondPressClock
  end, 300) then
    bot:fail("the clock never reached the second swap: " .. bot:stateSummary())
  end
  bot:tap(keys.swap, 10)
  Stack.swap = swap
  bot:log("the swaps landed on clocks " .. table.concat(swapClocks, " and ") .. ", the solution's are 70 apart")
  menus.expectResult(bot, loc("pl_you_win"), "chain-combo-won")
  bot:log("the solution's second swap during the clear made the x2 a +5 and won the puzzle")
  -- the chain that wins also completes the last card, so its 0.4 second stamp plays out on the result screen
  bot:wait(30)
  bot:shot("chain-combo-won-settled")
  config.puzzle_level = puzzleLevel
  bot:quit()
end
