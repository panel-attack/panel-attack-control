--- List every bundled puzzle's UUIDs, one tab-separated line per puzzle: name, UUID, v3 UUID, v4 UUID, stack
--- Run it on two checkouts and pair the lines by name to find the puzzles whose UUID a change moved,
--- which is what a score migration has to carry across. The v3 and v4 UUIDs are the keys older score files
--- use, which their upgrade recomputes from the puzzle's current data.
local Puzzle = require("common.engine.Puzzle")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

return function(bot)
  local collected
  quietLogging.runQuietly(function()
    collected = solutionReplay.loadBundledPuzzles()
  end)

  for _, entry in ipairs(collected) do
    bot:log("UUID\t" .. entry.name .. "\t" .. entry.puzzle.UUID .. "\t" .. Puzzle.getV1UUID(entry.puzzle) .. "\t"
            .. Puzzle.getV2UUIDOld(entry.puzzle) .. "\t" .. entry.puzzle.stack)
  end
  bot:log(#collected .. " puzzles listed")
end
