--- Trace a mission's recorded solution, board by board
--- Logs the board every time its colors move, then whether the recording solved it.
--- @required mission  The first mission whose name contains this text
--- @arg file  A puzzle file to look in instead of the game's missions and the built ones
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local stackStatus = require("tools.panelAttackControlRuntime.scripts.cpu.trace.stackStatus")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")

return function(bot)
  local fragment = bot:getArg("mission")
  local mission = cpuRun.findMission(bot, fragment)
  bot:log(mission.name)

  quietLogging.runQuietly(function()
    local match, stack = cpuRun.startPuzzleMatch(mission.puzzle, 10)
    match.computerPlayers[1] = HeadlessMission.newSolutionPlayer(mission.puzzle, stack)

    local previous = nil
    for _ = 1, 3600 do
      match:run()
      local now = picture(stack)
      if now ~= previous then
        bot:log(stackStatus.describeWithRiseLock(stack))
        bot:log(now)
        previous = now
      end
      if match:hasEnded() then
        bot:log("ended: " .. (stack.game_over_clock <= 0 and "solved" or "failed"))
        break
      end
    end
  end)
end
