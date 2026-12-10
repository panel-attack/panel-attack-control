--- Replay every bundled puzzle's recorded solution and report the ones it no longer beats
--- A recorded solution is the puzzle's own proof that it is solvable, so one that stops winning is
--- either a broken puzzle or a rule change nobody meant to make.
--- @flag verbose  List every puzzle with its goals, not only the failures
local InputCompression = require("common.data.InputCompression")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

return function(bot)
  local collected
  quietLogging.runQuietly(function()
    collected = solutionReplay.loadBundledPuzzles()
  end)

  local withSolution, won, failures = 0, 0, {}
  for _, entry in ipairs(collected) do
    if entry.puzzle.solution then
      withSolution = withSolution + 1
      local inputs = InputCompression.decompressInputString2(entry.puzzle.solution)
      -- branches before puzzle goals have no goalsToFile
      local goals = entry.puzzle.goalsToFile and table.concat(entry.puzzle:goalsToFile(), ", ") or ""
      local frame
      quietLogging.runQuietly(function()
        local _
        _, frame = solutionReplay.play(entry.puzzle, inputs)
      end)
      if frame then
        won = won + 1
        if bot:getArg("verbose") then
          bot:log(string.format("  %-46s %-12s won %4d of %4d  %s", entry.name, entry.puzzle.startTiming, frame, #inputs, goals))
        end
      else
        failures[#failures + 1] = string.format("  %-46s %-12s LOST, solution is %d frames  %s",
                                                entry.name, entry.puzzle.startTiming, #inputs, goals)
      end
    end
  end

  for _, failure in ipairs(failures) do
    bot:log(failure)
  end
  bot:log(#collected .. " puzzles loaded, " .. withSolution .. " with a recorded solution, " .. won .. " of those still won")
  if won < withSolution then
    bot:fail(withSolution - won .. " recorded solutions no longer beat their puzzle")
  end
end
