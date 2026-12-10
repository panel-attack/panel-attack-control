--- Trace a CPU through one mission, board by board
--- Logs the board every time its colors move, and every plan the CPU commits with the board it planned from. At the end
--- it logs everything the CPU pressed, compressed the way a puzzle file's Solution is.
--- STATE_BASED_CPU_TRACE in the environment has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required mission  The first mission whose name contains this text
--- @arg file  A puzzle file to look in instead of the game's missions and the built ones
--- @arg frames  The longest the puzzle may run, 4000 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local stackStatus = require("tools.panelAttackControlRuntime.scripts.cpu.trace.stackStatus")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local InputCompression = require("common.data.InputCompression")

return function(bot)
  local cpu, fragment = bot:getArg("cpu"), bot:getArg("mission")
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 4000)
  local mission = cpuRun.findMission(bot, fragment)
  bot:log(mission.name)

  quietLogging.runQuietly(function()
    local match, stack = cpuRun.startPuzzleMatch(mission.puzzle, mission.level or 10)
    local player = HeadlessMission.loadPlayer(cpu, match, stack)
    player.strict = false
    match.computerPlayers[1] = player
    local brain = player.implementation

    local previous, seen, decision = nil, {}, nil
    for _ = 1, maxFrames do
      match:run()
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left, tostring(brain.mode),
                                plan.description))
        end
      end
      local now = picture(stack, {converting = true})
      if now ~= previous then
        bot:log(stackStatus.describeWithRiseLock(stack))
        bot:log(now)
        previous = now
      end
      if match:hasEnded() then
        bot:log("ended at clock " .. stack.clock .. ": " .. (stack.game_over_clock <= 0 and "solved" or "failed"))
        -- The last presses, by the frame each is read on: the input at index k is read when the clock stands at k - 1.
        local last = {}
        for index = math.max(1, #stack.confirmedInput - 24), #stack.confirmedInput do
          last[#last + 1] = string.format("%d:%s", index - 1, stack.confirmedInput[index])
        end
        bot:log("game over clock " .. stack.game_over_clock .. ", last inputs " .. table.concat(last, " "))
        bot:log("pressed " .. InputCompression.compressInputTable(stack.confirmedInput))
        break
      end
    end
  end)
end
