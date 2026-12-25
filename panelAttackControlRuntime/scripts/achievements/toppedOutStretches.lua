--- Replay a saved game headless and list its topped out stretches as the achievements measure them
--- Logs each stretch of Stack:isToppedOut of frames the stack's top row held a panel or resting garbage, longer than --min frames, with
--- what the top row held on the frame that broke it, and the frames health drained.
--- @required replay  A replay file: an absolute path, or one under the save directory
--- @arg min  The shortest stretch listed, in frames, 60 by default
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local matchStacks = require("tools.panelAttackControlRuntime.scripts.lib.matchStacks")
local ReplayV3 = require("common.data.ReplayV3")
local Match = require("common.engine.Match")
local json = require("common.lib.dkjson")
local ToppedOutDetector = require("client.src.achievements.detectors.ToppedOutDetector")

local function readReplay(bot, path)
  return diskFiles.readFile(path) or love.filesystem.read(path) or bot:fail("cannot read " .. path)
end

-- what each top row column holds: . empty, c color, g resting garbage, f falling garbage
local function describeTopRow(stack)
  local cells = {}
  for col = 1, stack.width do
    local panel = stack.panels[stack.height][col]
    if panel.isGarbage then
      cells[col] = panel.state == "falling" and "f" or "g"
    else
      cells[col] = panel.color ~= 0 and ("c:" .. panel.state) or "."
    end
  end
  return table.concat(cells, " ")
end

return function(bot)
  local minimum = tonumber(bot:getArg("min") or 60)
  quietLogging.runQuietly(function()
    local replay = ReplayV3.createFromTable(json.decode(readReplay(bot, bot:getArg("replay"))), true)
    local match = Match.createFromReplay(replay)
    for _, each in ipairs(match.stacks) do
      if each.setMaxRunsPerFrame then
        each:setMaxRunsPerFrame(1)
      end
    end
    match:start()
    local stack = matchStacks.getEngineStack(match)
    local detector = ToppedOutDetector(stack)
    local stretch, start, longest, drained, lastHealth = 0, 0, 0, 0, nil
    while not match:hasEnded() do
      match:run()
      if stack.health and lastHealth and stack.health < lastHealth then
        drained = drained + 1
      end
      lastHealth = stack.health
      if stack:isToppedOut() and not (stack.game_over_clock and stack.game_over_clock > 0) then
        if stretch == 0 then
          start = stack.clock
        end
        stretch = stretch + 1
        longest = math.max(longest, stretch)
      else
        if stretch >= minimum then
          bot:log(string.format("stretch %d-%d: %d frames (%.1f s), broken by top row [%s] health %d stop %d shake %d",
            start, stack.clock, stretch, stretch / 60, describeTopRow(stack), stack.health or -1, stack.stop_time, stack.shake_time))
        end
        stretch = 0
      end
    end
    bot:log(string.format("clock %d, longest stretch %d frames (%.1f s), health drained on %d frames, stopwatch running %s",
      stack.clock, longest, longest / 60, drained, tostring(stack.stopWatchIsRunning)))
    local measured = detector:report({}).toppedOutFrames
    bot:log(string.format("the achievements' detector measured %d frames (%.1f s)", measured, measured / 60))
  end)
end
