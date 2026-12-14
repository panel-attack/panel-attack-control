--- Play the recorded solutions of the puzzle sets matching a name in the game window, one after another
--- Each puzzle is opened from the puzzle menu and solved by the game's own solution playback, so the goal box,
--- the cards and the verdict are what a player sees. The verdict and the puzzle's goals go to the log.
--- @arg set  Only the sets whose setName contains this text, combo_chain by default
--- @arg only  Only these puzzles, as a comma separated list of <set name text>#<puzzle number>; overrides set
--- @arg hold  Seconds to stay on each verdict before moving on, 2 by default
--- @flag shots  Photograph each verdict
local InputCompression = require("common.data.InputCompression")
local PuzzleSetIterator = require("client.src.PuzzleSetIterator")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local gameState = require("tools.panelAttackControlRuntime.scripts.lib.gameState")
local menus = require("tools.panelAttackControlRuntime.scripts.lib.menus")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

-- The puzzles were recorded at level 10, any other level plays their inputs on a different board
local SOLUTION_LEVEL = 10
local DEFAULT_SET = "combo_chain"

-- Every set under this one whose name contains the text, as the indices the menu addresses it by
---@param set table a PuzzleSet
---@param fragment string
---@param indices integer[] the path already walked
---@param found table[] filled with {set, indices}
local function collectSets(set, fragment, indices, found)
  for index, child in ipairs(set.puzzleSets or {}) do
    local path = {unpack(indices)}
    path[#path + 1] = index
    if child.setName:find(fragment, 1, true) and #(child.puzzles or {}) > 0 then
      found[#found + 1] = {set = child, indices = path}
    end
    collectSets(child, fragment, path, found)
  end
end

-- The puzzles an only list names, in the order it names them. A name that matches no set fails the
-- command rather than quietly watching the rest of the list and calling that a success.
---@param bot ScriptBot
---@param root table the menu's root PuzzleSet
---@param only string
---@return table[] each {set, indices, index}
local function findNamedPuzzles(bot, root, only)
  local named = {}
  for fragment, number in only:gmatch("([^,#]+)#(%d+)") do
    local found = {}
    collectSets(root, fragment, {}, found)
    if not found[1] then
      bot:fail("no puzzle set matches " .. fragment)
    end
    named[#named + 1] = {set = found[1].set, indices = found[1].indices, index = tonumber(number)}
  end
  return named
end

-- Opens one puzzle from the puzzle menu and lets the game play its recorded solution to the verdict
---@param bot ScriptBot
---@param entry table {set, indices}
---@param index integer
---@return string verdict
---@return string made what the solution made, as goals
local function watchPuzzle(bot, entry, index)
  local menu = gameState.getTopScene()
  config.puzzle_level = SOLUTION_LEVEL
  if menu.levelSlider then
    menu.levelSlider:setValue(SOLUTION_LEVEL)
  end
  menu.currentPuzzleSetIndices = entry.indices
  menu:startGame(menu.rootPuzzleSet, PuzzleSetIterator.makePuzzleSetIterator(menu.rootPuzzleSet, entry.indices, index))
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)

  local scene = gameState.getTopScene()
  local puzzle = scene:getCurrentPuzzle()
  if not puzzle.solution then
    return "no recorded solution", ""
  end
  -- the file holds the solution compressed; the scene plays the inputs it decompresses to
  if not scene:playPuzzleSolution(InputCompression.decompressInputString2(puzzle.solution)) then
    return "the solution would not play", ""
  end
  bot:waitSeconds(1)
  bot:waitForScene("PuzzleGameScene", menus.SCENE_FRAMES)
  bot:waitForMatchEnd()
  scene = gameState.getTopScene()

  return tostring(scene and scene.text or "no verdict"),
         table.concat(solutionReplay.toGoals(gameState.getCurrentMatch().stacks[1].engine.tally), ", ")
end

return function(bot)
  menus.openMainMenuEntry(bot, "mm_1_puzzle", "PuzzleMenuScene")
  -- the puzzle menu needs a claimed device before it will start anything, and the overlay wants a button held
  bot:repeatUntil(function()
    bot:press("return", 20)
  end, function(state)
    return state.hasDevice == true
  end, 20, 30)

  local root = gameState.getTopScene().rootPuzzleSet
  local queue = {}
  if bot:getArg("only") then
    queue = findNamedPuzzles(bot, root, bot:getArg("only"))
  else
    local found = {}
    collectSets(root, bot:getArg("set", DEFAULT_SET), {}, found)
    for _, entry in ipairs(found) do
      for index in ipairs(entry.set.puzzles) do
        queue[#queue + 1] = {set = entry.set, indices = entry.indices, index = index}
      end
    end
  end
  if #queue == 0 then
    bot:fail("no puzzle matches " .. tostring(bot:getArg("only") or bot:getArg("set", DEFAULT_SET)))
  end

  local hold = cpuRun.getNumberArg(bot, "hold", 2)
  local lost = 0
  for _, entry in ipairs(queue) do
    local puzzle = entry.set.puzzles[entry.index]
    local verdict, made = watchPuzzle(bot, entry, entry.index)
    bot:log(string.format("%s #%d  goals: %s  made: %s  %s", entry.set.setName, entry.index, table.concat(puzzle:goalsToFile(), ", "),
                          made, verdict))
    if verdict ~= loc("pl_you_win") then
      lost = lost + 1
    end
    if bot:getArg("shots") then
      bot:takeShot(entry.set.setName .. "-" .. entry.index)
    end
    bot:waitSeconds(hold)
    -- a played solution offers the same puzzle again, which is a running match the pause menu can leave
    while bot:getSceneName() == "PuzzleGameScene" and bot:hasMatchEnded() do
      bot:tapSelect(30)
    end
    menus.abortMatch(bot, "PuzzleMenuScene")
  end

  if lost > 0 then
    bot:fail(lost .. " solutions did not win")
  end
  bot:quit()
end
