--- Replay every bundled clear puzzle's recorded solution and count the garbage rows it reveals
--- Every board row that turns into panels takes one row from the panel source, so the count is how many
--- rows a garbage panel buffer has to cover for the solution to win on the same frame.
local InputCompression = require("common.data.InputCompression")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")
local PuzzleSource = require("common.engine.PuzzleSource")

return function(bot)
  local collected
  quietLogging.runQuietly(function()
    collected = solutionReplay.loadBundledPuzzles()
  end)

  local revealed = 0
  local original = PuzzleSource.getGarbagePanelRowString
  ---@param self PuzzleSource
  ---@param stack Stack
  PuzzleSource.getGarbagePanelRowString = function(self, stack)
    revealed = revealed + 1
    return original(self, stack)
  end

  local counted, lost = 0, 0
  for _, entry in ipairs(collected) do
    if entry.puzzle.puzzleType == "clear" and entry.puzzle.solution then
      revealed = 0
      local frame
      quietLogging.runQuietly(function()
        local _
        _, frame = solutionReplay.play(entry.puzzle, InputCompression.decompressInputString2(entry.puzzle.solution))
      end)
      counted = counted + 1
      if not frame then
        lost = lost + 1
      end
      bot:log(string.format("ROWS\t%s\t%d\t%s\t%s", entry.name, revealed, frame and ("won " .. frame) or "LOST",
                            entry.puzzle.garbageBuffer or ""))
    end
  end

  PuzzleSource.getGarbagePanelRowString = original
  bot:log(counted .. " clear puzzles replayed, " .. lost .. " lost")
end
