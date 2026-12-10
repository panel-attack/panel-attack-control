--- Score a CPU against the mission puzzles with its input budget counted
--- Logs a BUDGET line per puzzle with the presses spent and how many the budget refused.
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to replay each puzzle's recorded input
--- @arg filter  Only the puzzles whose name, set or tier contains this text
--- @arg file  A puzzle file to score on its own instead of the game's missions and the built ones, e.g. client/tests/StateBasedCPUMissions/BuiltMissions.json
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local InputBudget = require("common.engine.computerPlayers.InputBudget")

return function(bot)
  local id = bot:getArg("cpu")
  local missions = cpuRun.loadMissionsMatching(bot, bot:getArg("filter"))

  local lastBudget, lastPlayer = nil, nil
  local playerFor
  if id == "solutions" then
    bot:log(id .. " = the input string recorded with each puzzle")
    playerFor = function(mission, _, stack) return HeadlessMission.newSolutionPlayer(mission.puzzle, stack) end
  else
    bot:log(id .. " = common/engine/computerPlayers/" .. id)
    playerFor = function(_, match, stack)
      ---@class CountedBudget: InputBudget
      ---@field refused integer actions the budget turned down
      ---@field pressed integer actions the budget let through
      local budget = InputBudget.standard()
      budget.refused, budget.pressed = 0, 0
      local allowsActionAt, spendAction = budget.allowsActionAt, budget.spendAction
      ---@param self CountedBudget
      budget.allowsActionAt = function(self, clock)
        local allowed = allowsActionAt(self, clock)
        if not allowed then
          self.refused = self.refused + 1
        end
        return allowed
      end
      ---@param self CountedBudget
      budget.spendAction = function(self, clock)
        self.pressed = self.pressed + 1
        return spendAction(self, clock)
      end
      lastBudget = budget
      local player = HeadlessMission.loadPlayer(id, match, stack)
      player:setInputBudget(budget)

      return player
    end
  end
  local function makeDriver(mission, match, stack)
    lastBudget = nil
    lastPlayer = playerFor(mission, match, stack)
    return lastPlayer
  end

  quietLogging.runQuietly(function()
    local started = love.timer.getTime()
    local score = HeadlessMission.playMissions(missions, makeDriver, nil, function(mission, attempt)
      local pressed, refused = 0, 0
      if lastBudget then
        pressed, refused = lastBudget.pressed, lastBudget.refused
      end
      local total, longest, overruns = cpuRun.getThinkingSpent(lastPlayer.thinkBudget)
      bot:log(string.format("BUDGET %-56s %s pressed=%d refused=%d", mission.name, attempt.reason, pressed, refused))
      bot:log(string.format("%-8s %-56s frames=%-5d garbage=%-3d panels=%-3d think=%.0fms worst=%.1fms over=%d",
                            attempt.reason, mission.name, attempt.frames, attempt.garbageLeft, attempt.panelsLeft,
                            total * 1000, longest * 1000, overruns))
    end)
    cpuRun.reportTally(bot, score.byTier, "by tier:")
    cpuRun.reportTally(bot, score.bySet, "by set:")
    bot:log(string.format("%s solved %d of %d missions in %.0fs", id, score.solved, score.attempted,
                          love.timer.getTime() - started))
    bot:log("failed: " .. table.concat(score.failures, " "))
  end)
end
