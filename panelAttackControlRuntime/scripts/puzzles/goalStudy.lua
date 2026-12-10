--- Replay every bundled chain puzzle's recorded solution and propose the goals it could ask for
--- The proposal is what the solution actually made: each chain by the size it ended at, each combo by its size,
--- and Empty Board when the solution left no colored panel. It is a starting point for review, not a verdict.
--- @flag all  Study every puzzle, not only the ones typed chain
local InputCompression = require("common.data.InputCompression")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local solutionReplay = require("tools.panelAttackControlRuntime.scripts.puzzles.solutionReplay")

---The chains the solution made, the tally's own plus the one it was still in.
---
---Emptying the board wins a chain puzzle before its last link has finished popping, so the engine
---never counted that chain - it is put back here so it is proposed in size order with the rest.
---@param engine Stack
---@return table<integer, integer> size -> count
local function countChainsMade(engine)
  local chains = {}
  for size, count in pairs(engine.tally.chains) do
    chains[size] = count
  end
  if engine.chain_counter > 0 then
    chains[engine.chain_counter] = (chains[engine.chain_counter] or 0) + 1
  end

  return chains
end

return function(bot)
  local collected
  quietLogging.runQuietly(function()
    collected = solutionReplay.loadBundledPuzzles()
  end)

  bot:log(string.format("%-46s %-6s %-5s %-5s %s", "puzzle", "moves", "won", "left", "proposed Puzzle Type"))
  local studied = 0
  for _, entry in ipairs(collected) do
    local puzzle = entry.puzzle
    if puzzle.solution and (bot:getArg("all") or puzzle.puzzleType == "chain") then
      studied = studied + 1
      local engine, frame
      -- one board the client cannot replay is a board to look at, not a reason to lose the study's
      -- other two hundred results
      local ok, failure = pcall(quietLogging.runQuietly, function()
        engine, frame = solutionReplay.play(puzzle, InputCompression.decompressInputString2(puzzle.solution))
      end)
      if not ok then
        bot:log(string.format("%-46s %-6d %-5s %-5s %s", entry.name, puzzle.moves, "ERR", "-", tostring(failure)))
      else
        local goals = solutionReplay.toGoals({chains = countChainsMade(engine), combos = engine.tally.combos})
        local panelsLeft = engine:matchablePanelCount()
        if panelsLeft == 0 then
          table.insert(goals, 1, "Empty Board")
        end
        bot:log(string.format("%-46s %-6d %-5s %-5d %s", entry.name, puzzle.moves, frame and "yes" or "NO", panelsLeft,
                              table.concat(goals, ", ")))
      end
    end
  end
  bot:log(studied .. " puzzles studied")
end
