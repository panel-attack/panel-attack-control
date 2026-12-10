--- Count what a CPU would have to press to play each mission's recorded solution
--- Cursor cells moved plus swaps, as the engine counts them, with the densest window of presses.
--- @arg window  The window in frames the densest stretch is measured over, 600 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

return function(bot)
  local window = cpuRun.getNumberArg(bot, "window", 600)
  bot:log(string.format("%-46s %7s %7s %7s %8s %7s", "mission", "moves", "swaps", "frames", "densest", "APM"))
  quietLogging.runQuietly(function()
    local worst = {}
    for _, mission in ipairs(cpuRun.loadEveryMission()) do
      local mode = mission.puzzle:toGameMode()
      local match = Match(mission.puzzle:toPanelSource(false), mode.matchRules)
      local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
      stack:setMaxRunsPerFrame(1)
      match:start()
      match.computerPlayers[1] = HeadlessMission.newSolutionPlayer(mission.puzzle, stack)
      local events = {}
      local moves, swaps = 0, 0
      local lastFrame = 0
      for _ = 1, 3600 do
        match:run()
        local now = stack.cursorMoveCount + stack.swapCount
        if now > moves + swaps then
          for _ = moves + swaps + 1, now do events[#events + 1] = stack.clock end
          moves, swaps = stack.cursorMoveCount, stack.swapCount
          lastFrame = stack.clock
        end
        if match:hasEnded() then break end
      end
      local densest, from = 0, 1
      for to = 1, #events do
        while events[to] - events[from] >= window do from = from + 1 end
        densest = math.max(densest, to - from + 1)
      end
      local name = string.gsub(mission.name, "puzzle_set_name_", "")
      bot:log(string.format("%-46s %7d %7d %7d %8d %7d", name, moves, swaps, lastFrame, densest, math.floor(densest * 3600 / window)))
      worst[#worst + 1] = {densest, name}
    end
    table.sort(worst, function(a, b) return a[1] > b[1] end)
    bot:log(string.format("densest windows of %d frames: %d (%s), %d (%s), %d (%s)", window, worst[1][1], worst[1][2], worst[2][1],
                          worst[2][2], worst[3][1], worst[3][2]))
  end)
end
