--- Trace a mission's recorded solution, board by board
--- Logs the board every time its colours move, then whether the recording solved it.
--- @required mission  The first mission whose name contains this text
--- @arg file  A puzzle file to look in instead of the game's missions and the built ones
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

return function(bot)
  local fragment = bot:getArg("mission")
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
    local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
    cpuRun.seatAttacker(match, stack, mission.puzzle)
    stack:setMaxRunsPerFrame(1)
    match:start()
    match.computerPlayers[1] = HeadlessMission.newSolutionPlayer(mission.puzzle, stack)

    local previous = nil
    for _ = 1, 3600 do
      match:run()
      local now = picture(stack)
      if now ~= previous then
        bot:log(string.format("clock %d  cursor %d,%d  chain %d  stop %d  pre %d  shake %d  health %d  %s%s", stack.clock, stack.cur_row,
                              stack.cur_col, stack.chain_counter, stack.stop_time or 0, stack.pre_stop_time or 0, stack.shake_time or 0,
                              stack.health or 0, stack.rise_lock and "riseLocked " or "", stack:isToppedOut() and "toppedOut" or ""))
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
