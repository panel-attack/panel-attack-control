--- Print the end of a saved replay as a timeline of one stack's boards
--- Plays a replay headless and logs, for the chosen stack, every board its colors move to over the last frames before
--- the game ends: the picture, stop, pre-stop, shake, health, the blocks queued for it and the inputs pressed since the
--- board before.
--- @required replay  A replay file: an absolute path, or one under the save directory
--- @arg player  Which of the replay's stacks is traced, 1 by default
--- @arg last  How many frames before the end the timeline starts, 600 by default
--- @arg from  A clock to start the timeline at instead of --last
--- @arg to  A clock to stop at instead of the game's end
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local stackStatus = require("tools.panelAttackControlRuntime.scripts.cpu.trace.stackStatus")
local stackStyle = require("tools.panelAttackControlRuntime.scripts.cpu.stackStyle")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")

-- Every cell's color, a block's as #, as one string that changes whenever a color moves.
local function formatColors(stack)
  local cells = {}
  for row = 1, stack.height do
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      cells[#cells + 1] = panel.isGarbage and "#" or tostring(panel.color)
    end
  end

  return table.concat(cells)
end

-- The inputs pressed over the frames, run-length encoded, idle frames left as A.
local function formatInputsBetween(stack, first, last)
  local parts, previous, count = {}, nil, 0
  for clock = first, last do
    local input = stack.confirmedInput[clock] or "?"
    if input == previous then
      count = count + 1
    else
      if previous then parts[#parts + 1] = previous .. count end
      previous, count = input, 1
    end
  end
  if previous then parts[#parts + 1] = previous .. count end

  return table.concat(parts)
end

-- The stack's status line, with its top row and the garbage queued for it.
local function describe(stack)
  local incoming = stack.incomingGarbage
  local queued = incoming and incoming:len() > 0 and incoming:toString():gsub("\n", " ") or "-"
  return stackStatus.describe(stack) .. string.format("  rows %d  queued %s", stackStyle.findTopRow(stack), queued)
end

return function(bot)
  local path = bot:getArg("replay")
  if not path then
    bot:fail("give --replay")
  end
  local index = cpuRun.getNumberArg(bot, "player", 1)
  local last = cpuRun.getNumberArg(bot, "last", 600)

  quietLogging.runQuietly(function()
    local replay = cpuRun.loadReplay(bot, path)

    -- A game played to a frame cap never ends on its own: --to stops the first pass there.
    local cap = bot:getArg("to") and tonumber(bot:getArg("to")) or math.huge
    local match = cpuRun.startReplayMatch(replay)
    while not match:hasEnded() and match.stacks[index].clock < cap do
      match:run()
    end
    local endClock = match.stacks[index].clock
    local lines = {}
    for i, each in ipairs(match.stacks) do
      lines[#lines + 1] = string.format("stack %d: game over clock %d, clock %d", i, each.game_over_clock or -1, each.clock)
    end
    bot:log(table.concat(lines, "\n"))

    local from = cpuRun.getNumberArg(bot, "from", math.max(0, endClock - last))
    local to = cpuRun.getNumberArg(bot, "to", endClock)
    match = cpuRun.startReplayMatch(replay)
    local stack = match.stacks[index]
    while stack.clock < from and not match:hasEnded() do
      match:run()
    end
    local seen, pressedFrom = nil, stack.clock + 1
    while stack.clock <= to do
      local now = formatColors(stack)
      if now ~= seen then
        seen = now
        bot:log(describe(stack) .. "\n  inputs " .. formatInputsBetween(stack, pressedFrom, stack.clock) .. "\n"
                .. picture(stack, {rowDigits = 2}))
        pressedFrom = stack.clock + 1
      end
      if match:hasEnded() then
        break
      end
      match:run()
    end
    bot:log(describe(stack) .. "\n  inputs " .. formatInputsBetween(stack, pressedFrom, stack.clock))
  end)
end
