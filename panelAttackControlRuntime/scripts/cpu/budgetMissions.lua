--- Score a CPU against the mission puzzles with its input budget counted
--- Logs a BUDGET line per puzzle with the presses spent and how many the budget refused.
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to replay each puzzle's recorded input
--- @arg filter  Only the puzzles whose name, set or tier contains this text
--- @arg file  A puzzle file to score on its own instead of the game's missions and the built ones, e.g. tools/panelAttackControlRuntime/useCases/BuiltMissions.json
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMission = require("client.src.debug.HeadlessMission")
local InputBudget = require("common.engine.computerPlayers.InputBudget")

return function(bot)
  local id = bot:arg("cpu")
  local missions = cpuRun.missionsMatching(bot, bot:arg("filter"))

  local lastBudget = nil
  local driverFor
  if id == "solutions" then
    bot:log(id .. " = the input string recorded with each puzzle")
    driverFor = function(mission, _, stack) return HeadlessMission.solutionPlayer(mission.puzzle, stack) end
  else
    bot:log(id .. " = common/engine/computerPlayers/" .. id)
    driverFor = function(_, match, stack)
      ---@class CountedBudget: InputBudget
      ---@field refused integer inputs the budget turned down
      ---@field pressed integer inputs the budget let through
      local budget = InputBudget.standard()
      budget.refused, budget.pressed = 0, 0
      local allows, spend = budget.allows, budget.spend
      ---@param self CountedBudget
      budget.allows = function(self, clock)
        local ok = allows(self, clock)
        if not ok then self.refused = self.refused + 1 end
        return ok
      end
      ---@param self CountedBudget
      budget.spend = function(self, clock)
        self.pressed = self.pressed + 1
        return spend(self, clock)
      end
      lastBudget = budget
      local player = HeadlessMission.playerFor(id, match, stack)
      player.inputBudget = budget

      return player
    end
  end

  quietLogging.quietly(function()
    local started = love.timer.getTime()
    local score = HeadlessMission.score(missions, driverFor, nil, function(mission, attempt)
      local think = HeadlessMission.lastThinkBudget
      bot:log(string.format("BUDGET %-56s %s pressed=%d refused=%d", mission.name, attempt.reason, lastBudget and lastBudget.pressed or 0, lastBudget and lastBudget.refused or 0))
      bot:log(string.format("%-8s %-56s frames=%-5d garbage=%-3d panels=%-3d think=%.0fms worst=%.1fms over=%d benched=%d",
                            attempt.reason, mission.name, attempt.frames, attempt.garbageLeft, attempt.panelsLeft,
                            (think and think.totalCharged or 0) * 1000, (think and think.worstCharge or 0) * 1000,
                            think and think.overrunCount or 0, think and think.benchedFrames or 0))
    end)
    cpuRun.reportTally(bot, score.byTier, "by tier:")
    cpuRun.reportTally(bot, score.bySet, "by set:")
    bot:log(string.format("%s solved %d of %d missions in %.0fs", id, score.solved, score.attempted,
                          love.timer.getTime() - started))
    bot:log("failed: " .. table.concat(score.failures, " "))
  end)
end
