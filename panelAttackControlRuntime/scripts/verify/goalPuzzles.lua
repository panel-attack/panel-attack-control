--- Play two of the missions' goal puzzles and photograph the goal box
--- Plays the +5 of the novice combos (#5): loses it with a match of three that leaves too few panels for the five, then wins
--- it with its recorded solution's swaps. Then plays the x2 and +5 of the intermediate pre-setup combo chains: loses it with
--- the x2 made and the +5 out of reach, which leaves half the goal box completed, then wins it with its solution, whose
--- second swap lands while the first match is still clearing. Plays at level 10, the level the solutions were recorded at.
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local puzzleGames = require("tools.panelAttackControlRuntime.scripts.lib.puzzleGames")
local Stack = require("common.engine.Stack")

local COMBO_SET = "puzzle_set_name_novice_combos"
local COMBO_PUZZLE = 5
local CHAIN_COMBO_SET = "puzzle_set_name_intermediate_pre_setup_combo_chains"
local SOLUTION_LEVEL = 10
-- frames from the pre-setup puzzle's first swap to its second in the recorded solution, at the solution's level
local CHAIN_COMBO_SECOND_SWAP_FRAMES = 70

return function(bot)
  local puzzleLevel = config.puzzle_level
  config.puzzle_level = SOLUTION_LEVEL
  menus.waitForMainMenu(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  menus.claimDevices(bot, {menus.PLAYER_KEYS[2].swap})
  local keys = menus.PLAYER_KEYS[menus.getClaimedKeyboardIndex(bot)]

  puzzleGames.startPuzzle(bot, COMBO_SET, COMBO_PUZZLE)
  bot:takeShot("combo-start")
  -- the 4 in the middle row moved under the 4 above and over the 4 below matches three, leaving two 4s
  puzzleGames.swapAndSettle(bot, keys, 2, 3)
  puzzleGames.movePuzzleCursorTo(bot, keys, 2, 4)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_lose"), "combo-lost")
  bot:log("a match of three left the +5 out of reach and the puzzle was lost with no swap limit")
  puzzleGames.goToOfferedPuzzle(bot, keys)

  for _, swap in ipairs({{3, 1}, {3, 2}, {2, 3}, {1, 4}}) do
    puzzleGames.swapAndSettle(bot, keys, swap[1], swap[2])
  end
  puzzleGames.movePuzzleCursorTo(bot, keys, 3, 3)
  bot:tap(keys.swap, 10)
  menus.expectResult(bot, loc("pl_you_win"), "combo-won")
  bot:log("the solution's five swaps made the +5 and won the puzzle")
  puzzleGames.goToOfferedPuzzle(bot, keys)
  menus.abortMatch(bot, "PuzzleMenuScene")

  puzzleGames.startPuzzle(bot, CHAIN_COMBO_SET, 1)
  bot:takeShot("chain-combo-start")
  -- the 3 moved into the column of 3s clears them, and the 4 above drops between two 4s for an x2 of three, leaving two 4s
  puzzleGames.movePuzzleCursorTo(bot, keys, 3, 3)
  bot:tap(keys.swap, 10)
  if not bot:waitForState(function()
    local stack = puzzleGames.getEngineStack()
    return stack ~= nil and stack.tally.chains[2] == 1
  end, 900) then
    bot:fail("the x2 was never counted: " .. bot:summarizeState())
  end
  bot:wait(6)
  bot:takeShot("chain-combo-half-pop")
  menus.expectResult(bot, loc("pl_you_lose"), "chain-combo-half-lost")
  bot:log("the x2 alone completed half the goal box and left the +5 out of reach")
  puzzleGames.goToOfferedPuzzle(bot, keys)

  -- the engine clock of each swap the stack makes, to time the second swap from the first as the solution does
  local swapClocks = {}
  local swap = Stack.swap
  Stack.swap = function(stack, row, column)
    swapClocks[#swapClocks + 1] = stack.clock
    return swap(stack, row, column)
  end
  puzzleGames.movePuzzleCursorTo(bot, keys, 3, 3)
  local pressClock = puzzleGames.getEngineStack().clock
  bot:tap(keys.swap, 0)
  bot:waitForState(function()
    return #swapClocks == 1
  end, 60)
  local pressToSwapFrames = swapClocks[1] - pressClock
  puzzleGames.movePuzzleCursorTo(bot, keys, 3, 2)
  local secondPressClock = swapClocks[1] + CHAIN_COMBO_SECOND_SWAP_FRAMES - pressToSwapFrames
  if not bot:waitForState(function()
    return puzzleGames.getEngineStack().clock >= secondPressClock
  end, 300) then
    bot:fail("the clock never reached the second swap: " .. bot:summarizeState())
  end
  bot:tap(keys.swap, 10)
  Stack.swap = swap
  bot:log("the swaps landed on clocks " .. table.concat(swapClocks, " and ") .. ", the solution's are 70 apart")
  menus.expectResult(bot, loc("pl_you_win"), "chain-combo-won")
  bot:log("the solution's second swap during the clear made the x2 a +5 and won the puzzle")
  -- the chain that wins also completes the last card, so its 0.4 second stamp plays out on the result screen
  bot:wait(30)
  bot:takeShot("chain-combo-won-settled")
  config.puzzle_level = puzzleLevel
  bot:quit()
end
