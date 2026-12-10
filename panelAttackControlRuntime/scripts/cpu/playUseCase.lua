--- Open a use case puzzle for a person to play, and log what they pressed as a Solution
--- Walks to the puzzle menu and waits there for a device to be claimed - press a button on the controller you want. The
--- puzzle then opens as it would from the menu. Every attempt is logged as won or lost with its inputs compressed the
--- way a puzzle file's Solution is. Close the game to end.
--- @arg file  The puzzle file, tools/panelAttackControlRuntime/cpu/useCases/ModemBlockStagedUseCases.json by default
--- @arg puzzle  Which puzzle of its first set, 1 by default
--- @arg level  The level it is played at, 10 by default
--- @arg staged  A block already waiting to drop as each attempt begins, as widthxheight, 6x12 by default; none for no block
local InputCompression = require("common.data.InputCompression")
local PuzzleSet = require("client.src.PuzzleSet")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")

local DEFAULT_FILE = "tools/panelAttackControlRuntime/cpu/useCases/ModemBlockStagedUseCases.json"
-- a person takes as long as they take
local PATIENCE_FRAMES = 60 * 60 * 60

return function(bot)
  local sets = PuzzleSet.loadFromFile(bot:getArg("file", DEFAULT_FILE))
  local index = cpuRun.getNumberArg(bot, "puzzle", 1)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  if not sets or not sets[1] or not sets[1].puzzles[index] then
    bot:fail("no puzzle " .. index .. " in " .. bot:getArg("file", DEFAULT_FILE))
  end

  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  bot:log("press a button on the controller you want to play with")
  bot:waitForState(function(state)
    return state.hasDevice == true and not state.overlayActive
  end, PATIENCE_FRAMES)

  local menu = gameState.getTopScene()
  config.puzzle_level = level
  if menu.levelSlider then
    menu.levelSlider:setValue(level)
  end
  local root = PuzzleSet("use cases", "", {}, sets)
  menu.currentPuzzleSetIndices = {1}
  menu:startGame(root, PuzzleSetIterator.makePuzzleSetIterator(root, {1}, index))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)

  local stagedWidth, stagedHeight = string.match(bot:getArg("staged", "6x12"), "^(%d+)x(%d+)$")
  local attempt = 0
  while true do
    bot:waitForState(function()
      return bot:getSceneName() == "PuzzleGameScene" and not bot:hasMatchEnded()
    end, PATIENCE_FRAMES)
    if stagedWidth then
      gameState.getTopScene().match.stacks[1].engine.incomingGarbage:push({width = tonumber(stagedWidth), height = tonumber(stagedHeight),
                                                                            isMetal = false, isChain = true, frameEarned = 0})
    end
    bot:waitForMatchEnd(PATIENCE_FRAMES)
    attempt = attempt + 1
    local scene = gameState.getTopScene()
    local engine = scene.match.stacks[1].engine
    local inputs = table.concat(engine.confirmedInput)
    bot:log(string.format("attempt %d: %s after %d frames", attempt, tostring(scene.text or "no verdict"), engine.clock))
    bot:log("Solution: " .. InputCompression.compressInputString(inputs))
  end
end
