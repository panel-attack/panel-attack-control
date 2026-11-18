--- Score a CPU against the game's mission puzzles
--- Each puzzle's line is reported as it finishes, then the totals by tier and by set.
--- Every mission starts as it is written; on one that waits for the first input or swap the CPU is held to pressing within 60 frames of thinking.
--- After the game's missions come the CPU's own, every file in client/tests/<cpu>Missions, or the built ones for a CPU without that folder.
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to replay each puzzle's recorded input
--- @arg filter  Only the puzzles whose name, set or tier contains this text
--- @arg file  A puzzle file to score on its own instead of the game's missions and the CPU's, e.g. client/tests/StateBasedCPUMissions/BuiltMissions.json
--- @arg level  The level every mission is played at, instead of 10 or the level its set's name asks for (" at level 8")
--- @arg frames  The longest a mission may run before it counts as a timeout, 4000 by default
--- @arg set    Switches for a CPU under ablation, NAME=VALUE separated by commas, read from the global CPU_SWITCHES
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local HeadlessMission = require("client.src.debug.HeadlessMission")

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

  local driverFor
  local checks = cpuRun.noChecks()
  local totalRefused, totalOverBudget, totalLate = 0, 0, 0
  local unseenSites = {}
  if id == "solutions" then
    say(id .. " = the input string recorded with each puzzle")
    driverFor = function(mission, _, stack) return HeadlessMission.solutionPlayer(mission.puzzle, stack) end
  else
    say(id .. " = common/engine/computerPlayers/" .. id .. ", pressing within " .. cpuRun.THINK_ALLOWANCE_FRAMES
        .. " frames of thinking on a mission that waits for it")
    driverFor = function(_, match, stack)
      checks = cpuRun.noChecks()
      local player = HeadlessMission.playerFor(id, match, stack)
      -- HeadlessMission asks the player for its claims under CPU_VERIFY and for its statistics after every mission: a
      -- player that takes an observer answers both through its watch.
      local watch = cpuWatch.on(player.implementation, {claims = os.getenv("CPU_VERIFY") ~= nil,
                                                        audit = os.getenv("STATE_BASED_CPU_AUDIT") ~= nil})
      if watch then
        player.verify = function()
          return watch:verify()
        end
        player.statistics = function()
          return watch:statistics()
        end
      end
      return cpuRun.checked(player, match, stack, checks)
    end
  end

  quietLogging.quietly(function()
    local totalKinds, keptExamples, totalChecked, totalWrong = {}, {}, 0, 0
    local shadowChecked, shadowWrong, shadowMissed, shadowMillis, shadowFrames, shadowOffered = 0, 0, 0, 0, 0, 0
    local shadowWorst, totalDecisions, totalFrames = 0, 0, 0
    local totalRankings, totalCommits = 0, 0
    local found, audit, outranked = {}, {}, 0
    local started = love.timer.getTime()
    local score = HeadlessMission.score(missions, driverFor, maxFrames, function(mission, attempt)
      local think = HeadlessMission.lastThinkBudget
      local counted = HeadlessMission.lastStatistics
      say(string.format("%-8s %-56s frames=%-5d garbage=%-3d panels=%-3d rows=%-2d think=%.0fms worst=%.1fms over=%d decisions=%d refused=%d overBudget=%d thought=%d unseen=%d%s",
                        attempt.reason, mission.name, attempt.frames, attempt.garbageLeft, attempt.panelsLeft, attempt.rowsRevealed,
                        (think and think.totalCharged or 0) * 1000, (think and think.worstCharge or 0) * 1000,
                        think and think.overrunCount or 0,
                        counted and counted.decisions or 0, checks.refusedSwaps, checks.overBudget, checks.thought,
                        checks.unseenReads.count, checks.late and " (pressed late)" or ""))
      totalLate = totalLate + (checks.late and 1 or 0)
      for site, read in pairs(checks.unseenReads.sites) do
        unseenSites[site] = unseenSites[site] or {read = read, missions = 0, count = 0}
        unseenSites[site].missions = unseenSites[site].missions + 1
        unseenSites[site].count = unseenSites[site].count + read.count
      end
      totalRefused, totalOverBudget = totalRefused + checks.refusedSwaps, totalOverBudget + checks.overBudget
      totalDecisions = totalDecisions + (counted and counted.decisions or 0)
      totalRankings = totalRankings + (counted and counted.rankings or 0)
      for name, tally in pairs(counted and counted.audit or {}) do
        audit[name] = audit[name] or {}
        for key, value in pairs(tally) do
          audit[name][key] = (audit[name][key] or 0) + value
        end
      end
      for key, value in pairs(counted and counted.found or {}) do
        if string.find(key, "^most") then
          found[key] = math.max(found[key] or 0, value)
        else
          found[key] = (found[key] or 0) + value
        end
      end
      outranked = outranked + (counted and counted.auditOutranked or 0)
      for _, example in ipairs(counted and counted.auditExamples or {}) do
        say("         audit: " .. example)
      end
      totalCommits = totalCommits + (counted and counted.commits or 0)
      totalFrames = totalFrames + attempt.frames
      if attempt.failure then
        say(attempt.failure)
      end
      if not attempt.solved then
        local goals = {}
        for _, goal in ipairs(mission.puzzle.goals) do
          goals[#goals + 1] = goal.kind .. (goal.size and (" " .. goal.size) or "")
        end
        say(string.format("         goal: %s %s, moves=%d; made: %s; missing: %s", mission.puzzle.puzzleType,
                          table.concat(goals, ", "), mission.puzzle.moves or 0, attempt.made, attempt.missing))
      end
      local latency = counted and counted.inputLatency
      if latency and latency.started > 0 then
        say(string.format("         input latency: plans=%d total=%df mean=%.1ff worst=%df",
                          latency.started, latency.totalFrames, latency.totalFrames / latency.started, latency.worstFrames))
      end
      -- only when the double-checking is on: how often this puzzle tested the version's picture of
      -- the board against the game's, and how often the two disagreed
      local checked = HeadlessMission.verification
      if checked.checked > 0 then
        say(string.format("         board checked %d times, disagreed %d%s", checked.checked, checked.wrong,
                          checked.firstFailure and ("; first " .. checked.firstFailure) or ""))
        for kind, count in pairs(checked.kinds) do
          totalKinds[kind] = (totalKinds[kind] or 0) + count
        end
        for _, example in ipairs(checked.examples) do
          if #keptExamples < 6 then
            keptExamples[#keptExamples + 1] = mission.name .. " " .. example
          end
        end
        if checked.shadowChecked + checked.shadowMissed > 0 then
          say(string.format("         the engine replayed %d of them and disagreed %d (%d it could not reach), %d frames in %.0fms, %.1f candidates on offer a claim%s",
                            checked.shadowChecked, checked.shadowWrong, checked.shadowMissed,
                            checked.shadowFrames, checked.shadowMillis,
                            checked.shadowOffered / math.max(1, checked.shadowChecked + checked.shadowMissed),
                            checked.shadowFailure and ("; first " .. checked.shadowFailure) or ""))
        end
        totalChecked, totalWrong = totalChecked + checked.checked, totalWrong + checked.wrong
        shadowChecked = shadowChecked + checked.shadowChecked
        shadowWrong = shadowWrong + checked.shadowWrong
        shadowMissed = shadowMissed + checked.shadowMissed
        shadowMillis = shadowMillis + checked.shadowMillis
        shadowFrames = shadowFrames + checked.shadowFrames
        shadowOffered = shadowOffered + checked.shadowOffered
        shadowWorst = math.max(shadowWorst, checked.shadowWorst)
        HeadlessMission.resetVerification()
      end
    end)
    if totalRankings > 0 and found.ranked then
      local per = function(value) return (value or 0) / totalRankings end
      say(string.format("per ranking: matches %.1f + downstack %.1f + links %.1f + inserts %.1f + extended %.1f + ahead %.1f = %.1f ranked, %.1f routed",
                        per(found.matches), per(found.downstack), per(found.links), per(found.inserts),
                        per(found.extended), per(found.ahead), per(found.ranked), per(found.routed)))
      say(string.format("totals: matches %d, downstack %d, links %d, inserts %d, extended %d, ahead %d, ranked %d, routed %d; %d rankings offered nothing, %d ended standing still",
                        found.matches or 0, found.downstack or 0, found.links or 0, found.inserts or 0,
                        found.extended or 0, found.ahead or 0, found.ranked or 0, found.routed or 0,
                        found.nothingOffered or 0, found.stoodStill or 0))
      say(string.format("standing still: %d because waiting outranked every move, %d because nothing on offer could be pressed",
                        found.stoodStillByChoice or 0, found.stoodStillNoRoute or 0))
      say(string.format("  waiting was offered on: %d a clear running, %d the chain counter, %d a panel still flagged chaining",
                        found.waitedOnClearing or 0, found.waitedOnChainCounter or 0, found.waitedOnChainFlag or 0))
      say(string.format("%d plans were dropped before ranking as costing more moves than the puzzle had left",
                        found.unaffordable or 0))
      say(string.format("at the %d rankings that committed a plan: %.1f candidates ranked (most %d), %.1f routed (most %d)",
                        totalCommits, (found.rankedAtCommit or 0) / math.max(1, totalCommits), found.mostRankedAtCommit or 0,
                        (found.routedAtCommit or 0) / math.max(1, totalCommits), found.mostRoutedAtCommit or 0))
    end
    if next(audit) then
      say("what each finder claimed, against what the engine did with it:")
      say("  finder      offered    held   ended  cursor              refused  no match  mid-cascade    combo right  over  under    chain right  over  under    block right  over  under    standing right  off by    running right  over  under")
      local names = {}
      for name in pairs(audit) do
        names[#names + 1] = name
      end
      table.sort(names)
      local function share(part, whole)
        return string.format("%5.1f%%", part / math.max(1, whole) * 100)
      end
      for _, name in ipairs(names) do
        local t = audit[name]
        -- Each figure is out of something different: a plan the puzzle ended under says nothing, a
        -- plan pressed into a running clear says nothing about whose match came first, and a plan
        -- that claimed a clear and made none says nothing about the size of a match.
        local live = t.checked - t.ended
        local standing = live - t.midCascade
        local comparable = standing - t.noMatch
        local running = (t.runningRight or 0) + (t.runningOver or 0) + (t.runningUnder or 0)
        say(string.format("  %-10s %7d %7d %7s %7s %22s %9s %12s    %11s %5d %6d    %11s %5d %6d    %11s %5d %6d    %14s %6.2f    %13s %5d %6d",
                          name, t.checked, t.held or 0, share(t.ended, t.checked),
                          share(t.cursorRight, t.cursorRight + t.cursorWrong), string.format("%s live %d proj %d", share(t.refused, live), t.refusedLive, t.refusedProjected),
                          share(t.noMatch, standing), share(t.midCascade, live),
                          share(t.comboRight, comparable), t.comboOver, t.comboUnder,
                          share(t.chainRight, comparable), t.chainOver, t.chainUnder,
                          share(t.garbageRight, comparable), t.garbageOver, t.garbageUnder,
                          share(t.standingRight, comparable), t.standingOff / math.max(1, comparable),
                          share(t.runningRight or 0, running), t.runningOver or 0, t.runningUnder or 0))
      end
    end
    if next(audit) then
      say(string.format("plans the engine played better than the highest ranked it played, for no more swaps: %d", outranked))
    end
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
    if shadowChecked + shadowMissed > 0 then
      say(string.format("the engine replayed %d claims and disagreed with %d, %d it could not reach; %d frames in %.0fms, %.2fms a claim",
                        shadowChecked, shadowWrong, shadowMissed, shadowFrames, shadowMillis,
                        shadowMillis / math.max(1, shadowChecked + shadowMissed)))
      local perClaim = shadowMillis / math.max(1, shadowChecked + shadowMissed)
      local offered = shadowOffered / math.max(1, shadowChecked + shadowMissed)
      say(string.format("the longest single replay was %.2fms, against a ceiling of 8ms a frame", shadowWorst))
      say(string.format("%d frames of play: %d decisions, %d of them ranked candidates, %d plans committed",
                        totalFrames, totalDecisions, totalRankings, totalCommits))
      say(string.format("a ranking every %.1f frames, so it is allowed %.1fms at 4ms a frame; one replay of the chosen plan is %.2fms",
                        totalFrames / math.max(1, totalRankings),
                        totalFrames / math.max(1, totalRankings) * 4, perClaim))
      say(string.format("replaying all %.1f candidates at every ranking would be %.0fms where %.1fms is allowed, %.0f times over",
                        offered, perClaim * offered, totalFrames / math.max(1, totalRankings) * 4,
                        perClaim * offered / math.max(0.001, totalFrames / math.max(1, totalRankings) * 4)))
      say(string.format("but a plan is committed only every %.0f frames, %.0fms of allowance: replaying %.1f candidates there is %.0fms, %.0f%% of it",
                        totalFrames / math.max(1, totalCommits), totalFrames / math.max(1, totalCommits) * 4,
                        offered, perClaim * offered,
                        perClaim * offered / math.max(0.001, totalFrames / math.max(1, totalCommits) * 4) * 100))
    end
    if totalChecked > 0 then
      say(string.format("board claims tested %d, the game disagreed with %d", totalChecked, totalWrong))
      local kinds = {}
      for kind, count in pairs(totalKinds) do
        kinds[#kinds + 1] = {kind = kind, count = count}
      end
      table.sort(kinds, function(left, right) return left.count > right.count end)
      for _, entry in ipairs(kinds) do
        say(string.format("  %-20s %d cells", entry.kind, entry.count))
      end
      for _, example in ipairs(keptExamples) do
        say("  " .. example)
      end
    end
    say("failed: " .. table.concat(score.failures, " "))
  end)
end
