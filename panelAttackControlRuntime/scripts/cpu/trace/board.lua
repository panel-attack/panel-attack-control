--- Trace a CPU through a board written as a stack string
--- Logs the board every time its colours move, then whether the puzzle was solved.
--- @arg stack  The board as a puzzle stack string
--- @arg file  A puzzle file to take the board from instead, with its stop and shake time and its buffers
--- @arg puzzle  Which puzzle of the file's first set, 1 by default
--- @arg type  The puzzle type: chain, moves or clear, chain by default
--- @required cpu  A folder under common/engine/computerPlayers, or solutions to press the puzzle's recorded Solution
--- @arg stop  The stop time the board starts with, none by default
--- @arg staged  A block already waiting to drop as play begins, as widthxheight, none by default
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local HeadlessMission = require("tools.panelAttackControlRuntime.scripts.cpu.HeadlessMission")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local Puzzle = require("common.engine.Puzzle")
local PuzzleSet = require("client.src.PuzzleSet")

return function(bot)
  local puzzle
  if bot:getArg("file") then
    puzzle = PuzzleSet.loadFromFile(bot:getArg("file"))[1].puzzles[tonumber(bot:getArg("puzzle", "1"))]
  else
    puzzle = Puzzle({stack = bot:getArg("stack"), puzzleType = bot:getArg("type", "chain"), moves = 0, stopTime = tonumber(bot:getArg("stop"))})
  end

  quietLogging.runQuietly(function()
    local mode = puzzle:toGameMode()
    local match = Match(puzzle:toPanelSource(false), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(10), true, "controller")
    stack:setMaxRunsPerFrame(1)
    match:start()
    local stagedWidth, stagedHeight = string.match(bot:getArg("staged", ""), "^(%d+)x(%d+)$")
    if stagedWidth then
      stack.incomingGarbage:push({width = tonumber(stagedWidth), height = tonumber(stagedHeight), isMetal = false, isChain = true,
                                  frameEarned = 0})
    end
    local player = bot:getArg("cpu") == "solutions" and HeadlessMission.newSolutionPlayer(puzzle, stack)
      or HeadlessMission.loadPlayer(bot:getArg("cpu"), match, stack)
    match.computerPlayers[1] = player
    local brain = player.implementation

    local previous, seen, decision = nil, {}, nil
    for _ = 1, 3600 do
      match:run()
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames): %s", stack.clock, plan.left, plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      local now = picture(stack)
      if now ~= previous then
        bot:log(string.format("clock %d  chain %d", stack.clock, stack.chain_counter))
        bot:log(now)
        previous = now
      end
      if match:hasEnded() then
        local panels = 0
        for row = 1, stack.height do
          for col = 1, stack.width do
            local p = stack.panels[row][col]
            if not p.isGarbage and p.color ~= 0 and p.color ~= 9 then panels = panels + 1 end
          end
        end
        bot:log(string.format("ended at clock %d: %s, panels left %d", stack.clock,
                              stack.game_over_clock <= 0 and "solved" or "failed", panels))
        break
      end
    end
  end)
end
