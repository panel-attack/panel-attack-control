--- Trace NewHorizon through a board written as a stack string
--- Logs the board every time its colours move, then whether the puzzle was solved.
--- @required stack  The board as a puzzle stack string
--- @arg type  The puzzle type: chain, moves or clear, chain by default
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMission = require("client.src.debug.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local Puzzle = require("common.engine.Puzzle")

return function(bot)
  local puzzle = Puzzle({stack = bot:arg("stack"), puzzleType = bot:arg("type", "chain"), moves = 0})

  quietLogging.quietly(function()
    local mode = puzzle:toGameMode()
    local match = Match(puzzle:toPanelSource(false), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
    stack:setMaxRunsPerFrame(1)
    match:start()
    match.computerPlayers[1] = HeadlessMission.playerFor("NewHorizon", match, stack)

    local previous = nil
    for _ = 1, 3600 do
      match:run()
      local now = picture(stack)
      if now ~= previous then
        bot:log(string.format("clock %d  chain %d", stack.clock, stack.chain_counter))
        bot:log(now)
        previous = now
      end
      if match:hasEnded() then
        local panels = 0
        for row = 1, stack.height do
          for col = 1, stack.width do
            local p = stack.panels[row][col]
            if not p.isGarbage and p.color ~= 0 and p.color ~= 9 then panels = panels + 1 end
          end
        end
        bot:log(string.format("ended at clock %d: %s, panels left %d", stack.clock,
                              stack.game_over_clock <= 0 and "solved" or "failed", panels))
        break
      end
    end
  end)
end
