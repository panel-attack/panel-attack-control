--- Find recorded mission solutions that walk a panel across a clear before it pops
--- Lists every panel swapped into a cell whose panel below is matched, popping or popped, that then
--- comes to rest along the same row on a panel that is not clearing: the clear was the floor it crossed on.
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

local MAX_FRAMES = 3600
local CLEARING = {matched = true, popping = true, popped = true}

---The row and column the panel stands in on the stack, nil where it has gone.
---@param stack table
---@param panel table
---@return integer? row
---@return integer? col
local function findPanelPosition(stack, panel)
  for row = 1, stack.height do
    for col = 1, stack.width do
      if stack.panels[row][col] == panel then
        return row, col
      end
    end
  end
end

---Notes every colour panel being swapped over a clearing panel that is not garbage, with where and when.
---@param stack table
---@param over table<table, {row: integer, col: integer, clock: integer}>
local function markCrossings(stack, over)
  for row = 2, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      local below = stack.panels[row - 1][col]
      if not over[panel] and panel.color ~= 0 and not panel.isGarbage and panel.state == "swapping"
        and CLEARING[below.state] and not below.isGarbage then
        over[panel] = {row = row, col = col, clock = stack.clock}
      end
    end
  end
end

---Logs each noted panel that has come to rest on its row, in another column, on a panel that is not clearing.
---@param bot ScriptBot
---@param mission table
---@param stack table
---@param over table<table, {row: integer, col: integer, clock: integer}>
---@param reported table<table, boolean>
---@return integer found how many were logged
local function reportLandings(bot, mission, stack, over, reported)
  local found = 0
  for panel, entry in pairs(over) do
    local row, col
    if not reported[panel] then
      row, col = findPanelPosition(stack, panel)
    end
    local under = row and row > 1 and stack.panels[row - 1][col]
    local onGround = under and under.color ~= 0 and not CLEARING[under.state] and panel.state == "normal"
    if row == entry.row and col ~= entry.col and onGround then
      reported[panel] = true
      found = found + 1
      bot:log(string.format("%-50s clock %4d  row %d  crossed col %d -> %d", mission.name, entry.clock, row, entry.col, col))
    end
  end

  return found
end

---@param bot ScriptBot
return function(bot)
  local found = 0
  quietLogging.runQuietly(function()
    for _, mission in ipairs(cpuRun.loadEveryMission()) do
      local mode = mission.puzzle:toGameMode()
      local match = Match(mission.puzzle:toPanelSource(false), mode.matchRules)
      local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
      stack:setMaxRunsPerFrame(1)
      match:start()
      match.computerPlayers[1] = HeadlessMission.newSolutionPlayer(mission.puzzle, stack)
      local over, reported = {}, {}
      for _ = 1, MAX_FRAMES do
        match:run()
        markCrossings(stack, over)
        found = found + reportLandings(bot, mission, stack, over, reported)
        if match:hasEnded() then
          break
        end
      end
    end
  end)
  bot:log(string.format("%d crossings", found))
end
