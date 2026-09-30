--- Cut a versus situation out of a saved replay at a frame
--- Plays the replay headless to the frame and logs a CpuVersusSituation for common/tests/engine: the stack's board with each block as a letter, the cursor, the rise and timing fields, the garbage on its way from the opponent, and the presses still inside the input window, counted the way the arena counts them.
--- @required replay  A replay file: an absolute path, or one under the save directory
--- @required frame  The clock the stack is cut at
--- @arg player  Which of the replay's stacks is cut, 1 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local InputBudget = require("common.engine.computerPlayers.InputBudget")
local ReplayV3 = require("common.data.ReplayV3")
local Match = require("common.engine.Match")
local json = require("common.lib.dkjson")

local LETTERS = "abcdefghijklmnopqrstuvwxyz"
local FIELDS = {"displacement", "rise_timer", "speed", "stop_time", "pre_stop_time", "shake_time", "health"}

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

-- The board top row first, a letter for every cell of a block, one letter per block.
local function rowsOf(stack)
  local letterOf, used = {}, 0
  local rows = {}
  for row = stack.height, 1, -1 do
    local line = {}
    for col = 1, stack.width do
      local panel = stack.panels[row][col]
      if panel.isGarbage then
        if not letterOf[panel.garbageId] then
          used = used + 1
          letterOf[panel.garbageId] = LETTERS:sub(used, used)
        end
        line[col] = letterOf[panel.garbageId]
      else
        line[col] = tostring(panel.color)
      end
    end
    rows[#rows + 1] = string.format("%q", table.concat(line))
  end

  return rows
end

-- The garbage on its way to the stack from the opponent's queue: staged pieces by the frame they were earned, relative to
-- the cut, and pieces in transit by the frames until they are handed over.
local function piecesFor(stack, opponent)
  local pieces = {}
  local queue = opponent.outgoingGarbage
  for _, garbage in ipairs(queue.stagedGarbage) do
    pieces[#pieces + 1] = string.format("{width = %d, height = %d%s, earned = %d}", garbage.width, garbage.height,
                                        garbage.isChain and ", isChain = true" or "", garbage.frameEarned - opponent.stopWatch)
  end
  local timers = queue.transitTimers
  for index = timers.first, timers.last do
    local at = timers[index]
    for _, garbage in ipairs(queue.garbageInTransit[at] or {}) do
      pieces[#pieces + 1] = string.format("{width = %d, height = %d%s, arrives = %d}", garbage.width, garbage.height,
                                          garbage.isChain and ", isChain = true" or "", at - stack.stopWatch)
    end
  end

  return pieces
end

return function(bot)
  local path = bot:arg("replay")
  local frame = cpuRun.number(bot, "frame", 0)
  local index = cpuRun.number(bot, "player", 1)

  quietLogging.quietly(function()
    local data = json.decode(readReplay(bot, path))
    local replay = data and ReplayV3.createFromTable(data, true)
    if not replay then
      bot:fail(path .. " is not a replay")
    end
    local match = Match.createFromReplay(replay)
    for _, each in ipairs(match.stacks) do
      if each.setMaxRunsPerFrame then
        each:setMaxRunsPerFrame(1)
      end
    end
    match:start()
    local stack = match.stacks[index]
    local opponent = match.stacks[index == 1 and 2 or 1]
    while stack.clock < frame and not match:hasEnded() do
      match:run()
    end

    local budget = InputBudget.standard()
    for clock = 1, stack.clock do
      budget:press(stack.confirmedInput[clock], clock)
    end
    local spent = budget:ages(stack.clock)

    local fields = {}
    for _, field in ipairs(FIELDS) do
      fields[#fields + 1] = string.format("%s = %s", field, tostring(stack[field]))
    end

    bot:log(string.format("%s player %d, cut at clock %d", path:match("[^/]+$"), index, stack.clock))
    bot:log(picture(stack, {rowDigits = 2}))
    bot:log(string.format("%d presses inside the window, %d left", #spent, budget:remaining(stack.clock)))
    bot:log("{")
    bot:log(string.format("  seed = %d, cursor = {%d, %d},", replay.panelSource.seed, stack.cur_row, stack.cur_col))
    bot:log("  rows = {" .. table.concat(rowsOf(stack), ", ") .. "},")
    bot:log("  fields = {" .. table.concat(fields, ", ") .. "},")
    bot:log("  pieces = {" .. table.concat(piecesFor(stack, opponent), ", ") .. "},")
    bot:log("  spent = {" .. table.concat(spent, ", ") .. "},")
    bot:log("}")
  end)
end
