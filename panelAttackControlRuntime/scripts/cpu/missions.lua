--- Score a CPU against the game's mission puzzles
--- Each puzzle's line is reported as it finishes, then the totals by tier and by set.
--- Every mission starts as it is written; on one that waits for the first input or swap the CPU is held to pressing within 60 frames of thinking.
--- After the game's missions come the CPU's own, every file in client/tests/<cpu>Missions, or the built ones for a CPU without that folder.
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to replay each puzzle's recorded input
--- @arg filter  Only the puzzles whose name, set or tier contains this text
--- @arg file  A puzzle file to score on its own instead of the game's missions and the built ones, e.g. tools/panelAttackControlRuntime/cpu/useCases/BuiltMissions.json
--- @arg level  The level every mission is played at, instead of 10 or the level its set's name asks for (" at level 8")
--- @arg frames  The longest a mission may run before it counts as a timeout, 4000 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")

return function(bot)
  local id = bot:arg("cpu")
  cpuRun.switches(bot)
  local function say(line)
    bot:log(line)
  end

  local missions = cpuRun.missionsMatching(bot, bot:arg("filter"))
  local level = bot:arg("level") and cpuRun.number(bot, "level", 10)
  local maxFrames = bot:arg("frames") and cpuRun.number(bot, "frames", 4000)
  for _, mission in ipairs(missions) do
    mission.level = level or mission.level
  end

  local playerFor
  local checks = cpuRun.noChecks()
  local totalRefused, totalOverBudget, totalLate = 0, 0, 0
  local unseenSites = {}
  if id == "solutions" then
    say(id .. " = the input string recorded with each puzzle")
    playerFor = function(mission, _, stack) return HeadlessMission.solutionPlayer(mission.puzzle, stack) end
  else
    say(id .. " = common/engine/computerPlayers/" .. id .. ", pressing within " .. cpuRun.THINK_ALLOWANCE_FRAMES
        .. " frames of thinking on a mission that waits for it")
    playerFor = function(_, match, stack)
      checks = cpuRun.noChecks()
      return cpuRun.checked(HeadlessMission.playerFor(id, match, stack), match, stack, checks)
    end
  end
  local lastPlayer
  local function driverFor(mission, match, stack)
    lastPlayer = playerFor(mission, match, stack)
    return lastPlayer
  end

  quietLogging.quietly(function()
    local started = love.timer.getTime()
    local score = HeadlessMission.score(missions, driverFor, maxFrames, function(mission, attempt)
      local total, longest, overruns = cpuRun.thinking(lastPlayer.thinkBudget)
      say(string.format("%-8s %-56s frames=%-5d garbage=%-3d panels=%-3d rows=%-2d think=%.0fms worst=%.1fms over=%d refused=%d overBudget=%d thought=%d unseen=%d%s",
                        attempt.reason, mission.name, attempt.frames, attempt.garbageLeft, attempt.panelsLeft, attempt.rowsRevealed,
                        total * 1000, longest * 1000, overruns, checks.refusedSwaps, checks.overBudget, checks.thought,
                        checks.unseenReads.count, checks.late and " (pressed late)" or ""))
      totalLate = totalLate + (checks.late and 1 or 0)
      for site, read in pairs(checks.unseenReads.sites) do
        unseenSites[site] = unseenSites[site] or {read = read, missions = 0, count = 0}
        unseenSites[site].missions = unseenSites[site].missions + 1
        unseenSites[site].count = unseenSites[site].count + read.count
      end
      totalRefused, totalOverBudget = totalRefused + checks.refusedSwaps, totalOverBudget + checks.overBudget
      if attempt.failure then
        say(attempt.failure)
      end
    end)
    cpuRun.reportTally(bot, score.byTier, "by tier:")
    cpuRun.reportTally(bot, score.bySet, "by set:")
    say(string.format("%s solved %d of %d missions in %.0fs", id, score.solved, score.attempted,
                      love.timer.getTime() - started))
    say(string.format("swaps the engine refused: %d; frames over the input budget: %d; first inputs past the allowance: %d",
                      totalRefused, totalOverBudget, totalLate))
    local sites = {}
    for site in pairs(unseenSites) do
      sites[#sites + 1] = site
    end
    table.sort(sites)
    say(string.format("lines that read what a player cannot see while thinking: %d", #sites))
    for _, site in ipairs(sites) do
      local fields = {}
      for field in pairs(unseenSites[site].read.fields) do
        fields[#fields + 1] = field
      end
      table.sort(fields)
      say(string.format("  %s read %s %d times in %d missions%s", site, table.concat(fields, ", "), unseenSites[site].count,
                        unseenSites[site].missions, (unseenSites[site].read.traceback:gsub("\n", "\n    "))))
    end
    say("failed: " .. table.concat(score.failures, " "))
  end)
end
