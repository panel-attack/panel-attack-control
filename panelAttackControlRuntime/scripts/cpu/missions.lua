--- Score a CPU against the game's mission puzzles
--- Each puzzle's line is reported as it finishes, then the totals by tier and by set.
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to replay each puzzle's recorded input
--- @arg filter  Only the puzzles whose name, set or tier contains this text
--- @arg file  A puzzle file to score on its own instead of the game's missions and the built ones, e.g. tools/panelAttackControlRuntime/useCases/BuiltMissions.json
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")

return function(bot)
  local id = bot:arg("cpu")
  cpuRun.switches(bot)
  local function say(line)
    bot:log(line)
  end

  local missions = cpuRun.missionsMatching(bot, bot:arg("filter"))

  local playerFor
  if id == "solutions" then
    say(id .. " = the input string recorded with each puzzle")
    playerFor = function(mission, _, stack) return HeadlessMission.solutionPlayer(mission.puzzle, stack) end
  else
    say(id .. " = common/engine/computerPlayers/" .. id)
    playerFor = function(_, match, stack) return HeadlessMission.playerFor(id, match, stack) end
  end
  local lastPlayer
  local function driverFor(mission, match, stack)
    lastPlayer = playerFor(mission, match, stack)
    return lastPlayer
  end

  quietLogging.quietly(function()
    local started = love.timer.getTime()
    local score = HeadlessMission.score(missions, driverFor, nil, function(mission, attempt)
      local total, longest, overruns = cpuRun.thinking(lastPlayer.thinkBudget)
      say(string.format("%-8s %-56s frames=%-5d garbage=%-3d panels=%-3d rows=%-2d think=%.0fms worst=%.1fms over=%d",
                        attempt.reason, mission.name, attempt.frames, attempt.garbageLeft, attempt.panelsLeft, attempt.rowsRevealed,
                        total * 1000, longest * 1000, overruns))
      if attempt.failure then
        say(attempt.failure)
      end
    end)
    cpuRun.reportTally(bot, score.byTier, "by tier:")
    cpuRun.reportTally(bot, score.bySet, "by set:")
    say(string.format("%s solved %d of %d missions in %.0fs", id, score.solved, score.attempted,
                      love.timer.getTime() - started))
    say("failed: " .. table.concat(score.failures, " "))
  end)
end
