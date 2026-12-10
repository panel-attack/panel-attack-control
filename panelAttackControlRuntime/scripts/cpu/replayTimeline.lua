--- Print the end of a saved replay as a timeline of one stack's boards
--- Plays a replay headless and logs, for the chosen stack, every board its colours move to over the last frames before the game ends: the picture, stop, pre-stop, shake, health, the blocks queued for it and the inputs pressed since the board before.
--- @required replay  A replay file: an absolute path, or one under the save directory
--- @arg player  Which of the replay's stacks is traced, 1 by default
--- @arg last  How many frames before the end the timeline starts, 600 by default
--- @arg from  A clock to start the timeline at instead of --last
--- @arg to  A clock to stop at instead of the game's end
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ReplayV3 = require("common.data.ReplayV3")
local Match = require("common.engine.Match")
local json = require("common.lib.dkjson")

local function readReplay(bot, path)
  local handle = io.open(path, "r")
  if handle then
    local text = handle:read("*a")
    handle:close()
    return text
  end
  local text = love.filesystem.read(path)
  if not text then
    bot:fail("cannot read " .. path)
  end

  return text
end

local function startReplayMatch(replay)
  local match = Match.createFromReplay(replay)
  for _, each in ipairs(match.stacks) do
    if each.setMaxRunsPerFrame then
      each:setMaxRunsPerFrame(1)
    end
  end
  match:start()

  return match
end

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

local function findTopRow(stack)
  for row = #stack.panels, 1, -1 do
    for col = 1, stack.width do
      if stack.panels[row][col].color ~= 0 then
        return row
      end
    end
  end

  return 0
end

local function describe(stack)
  local queued = stack.incomingGarbage and stack.incomingGarbage:len() > 0 and stack.incomingGarbage:toString():gsub("\n", " ") or "-"
  return string.format("clock %d  stop %d  pre-stop %d  shake %d  health %d  chain %d  cursor r%d c%d  rows %d  queued %s",
    stack.clock, stack.stop_time, stack.pre_stop_time or 0, stack.shake_time, stack.health or 0, stack.chain_counter or 0,
    stack.cur_row, stack.cur_col, findTopRow(stack), queued)
end

return function(bot)
  local path = bot:getArg("replay")
  if not path then
    bot:fail("give --replay")
  end
  local index = cpuRun.getNumberArg(bot, "player", 1)
  local last = cpuRun.getNumberArg(bot, "last", 600)

  quietLogging.runQuietly(function()
    local data = json.decode(readReplay(bot, path))
    local replay = data and ReplayV3.createFromTable(data, true)
    if not replay then
      bot:fail(path .. " is not a replay")
    end

    -- A game played to a frame cap never ends on its own: --to stops the first pass there.
    local cap = bot:getArg("to") and tonumber(bot:getArg("to")) or math.huge
    local match = startReplayMatch(replay)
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
    match = startReplayMatch(replay)
    local stack = match.stacks[index]
    while stack.clock < from and not match:hasEnded() do
      match:run()
    end
    local seen, pressedFrom = nil, stack.clock + 1
    while stack.clock <= to do
      local now = formatColors(stack)
      if now ~= seen then
        seen = now
        bot:log(describe(stack) .. "\n  inputs " .. formatInputsBetween(stack, pressedFrom, stack.clock) .. "\n" .. picture(stack, {rowDigits = 2}))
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
