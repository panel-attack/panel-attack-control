--- Trace a CPU through one mission, board by board
--- Logs the board every time its colours move, and every plan the CPU commits with the board it planned from. At the end it logs everything the CPU pressed, compressed the way a puzzle file's Solution is.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required mission  The first mission whose name contains this text
--- @arg file  A puzzle file to look in instead of the game's missions and the built ones
--- STATE_BASED_CPU_TRACE in the environment has the state-based CPU print every ranking.
--- @arg frames  The longest the puzzle may run, 4000 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local InputCompression = require("common.data.InputCompression")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

return function(bot)
  local cpu, fragment = bot:getArg("cpu"), bot:getArg("mission")
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 4000)
  local mission
  for _, m in ipairs(cpuRun.loadMissionsToPlay(bot)) do
    if string.find(m.name, fragment, 1, true) then mission = m break end
  end
  if not mission then
    bot:fail("no mission matches " .. fragment)
  end
  bot:log(mission.name)

  quietLogging.runQuietly(function()
    local mode = mission.puzzle:toGameMode()
    local match = Match(mission.puzzle:toPanelSource(false), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(mission.level or 10), true, "controller")
    cpuRun.seatAttacker(match, stack, mission.puzzle)
    stack:setMaxRunsPerFrame(1)
    match:start()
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
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left, tostring(brain.mode), plan.description))
        end
      end
      local now = picture(stack, {converting = true})
      if now ~= previous then
        bot:log(string.format("clock %d  cursor %d,%d  chain %d  stop %d  pre %d  shake %d  health %d  %s%s", stack.clock, stack.cur_row,
                              stack.cur_col, stack.chain_counter, stack.stop_time or 0, stack.pre_stop_time or 0, stack.shake_time or 0,
                              stack.health or 0, stack.rise_lock and "riseLocked " or "", stack:isToppedOut() and "toppedOut" or ""))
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
