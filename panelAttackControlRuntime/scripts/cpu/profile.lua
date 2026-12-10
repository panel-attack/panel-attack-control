--- Profile a CPU over versus games: where its time goes, and what chosen functions allocate
--- Samples the whole process with LuaJIT's profiler and keeps the samples taken inside the CPU's folder, by function
--- (self time) and by function including what it calls. --allocs wraps the named functions of the CPU's modules and counts
--- the calls and the heap each allocates, callees included; ComputerPlayer stops the collector while a CPU decides, so
--- the heap's growth across a call is what it allocated.
--- @required cpu  The CPU to profile, a folder under common/engine/computerPlayers
--- @required opponent  Its opponent, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 3 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg level  The level both play at, 10 by default
--- @arg top    How many functions each table lists, 40 by default
--- @arg allocs Functions to count allocations of, Module.function separated by commas (Board.copy,Reach.find)
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local profiler = require("jit.profile")

local SAMPLE_MILLIS = 1
local STACK_DEPTH = 40

---Wraps each named function so its calls and allocations are counted, and returns the counters.
---@param cpu string
---@param names string
---@return table<string, {calls: integer, allocated: number}>
local function wrapAllocations(cpu, names)
  local counters = {}
  for name in string.gmatch(names or "", "[^,]+") do
    local module, field = string.match(name, "^([%w_]+)[%.:]([%w_]+)$")
    local found, owner = pcall(require, "common.engine.computerPlayers." .. cpu .. "." .. tostring(module))
    if module and found and type(owner) == "table" and type(owner[field]) == "function" then
      local original = owner[field]
      local counter = {calls = 0, allocated = 0}
      counters[name] = counter
      local depth = 0
      owner[field] = function(...)
        -- recursion counted once, at its outermost call
        depth = depth + 1
        local before = collectgarbage("count")
        local results = {original(...)}
        depth = depth - 1
        counter.calls = counter.calls + 1
        if depth == 0 then
          counter.allocated = counter.allocated + collectgarbage("count") - before
        end
        return unpack(results)
      end
    else
      counters[name] = {calls = 0, allocated = 0, missing = true}
    end
  end

  return counters
end

local function play(cpu, opponent, seed, maxFrames, level)
  local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
  local match = Match(GeneratorSource(seed, true), mode.matchRules)
  local preset = LevelPresets.getModern(level)
  local left = match:createStackWithSettings(preset, false, "controller")
  local right = match:createStackWithSettings(preset, false, "controller")
  left:setMaxRunsPerFrame(1)
  right:setMaxRunsPerFrame(1)
  match:addTarget(left, right)
  match:addTarget(right, left)
  match:start()
  match.computerPlayers[1] = ComputerPlayer.load(cpu, left, match)
  match.computerPlayers[2] = ComputerPlayer.load(opponent, right, match)
  for _ = 1, maxFrames do
    match:run()
    if match:hasEnded() then
      break
    end
  end
end

local function sortByCount(counts)
  local rows = {}
  for name, count in pairs(counts) do
    rows[#rows + 1] = {name = name, count = count}
  end
  table.sort(rows, function(a, b)
    return a.count > b.count
  end)

  return rows
end

return function(bot)
  local cpu = bot:getArg("cpu")
  local opponent = bot:getArg("opponent")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 3)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local top = cpuRun.getNumberArg(bot, "top", 40)
  if cpu == opponent then
    bot:fail(cpu .. " cannot play itself: its modules are loaded once and the two would share them")
  end
  local folder = "computerPlayers/" .. cpu .. "/"
  local counters = wrapAllocations(cpu, bot:getArg("allocs"))

  local selfCounts, inclusiveCounts = {}, {}
  local inside, total = 0, 0
  local function onSample(thread)
    total = total + 1
    local stack = profiler.dumpstack(thread, "pFl\n", -STACK_DEPTH)
    if not string.find(stack, folder, 1, true) then
      return
    end
    inside = inside + 1
    local seen = {}
    local innermost
    for line in string.gmatch(stack, "[^\n]+") do
      if string.find(line, folder, 1, true) then
        innermost = line
        if not seen[line] then
          seen[line] = true
          inclusiveCounts[line] = (inclusiveCounts[line] or 0) + 1
        end
      end
    end
    selfCounts[innermost] = (selfCounts[innermost] or 0) + 1
  end

  bot:log(string.format("profile of %s vs %s at level %d over %d games", cpu, opponent, level, seedCount))
  quietLogging.runQuietly(function()
    profiler.start("fi" .. SAMPLE_MILLIS, onSample)
    for offset = 1, seedCount do
      play(cpu, opponent, cpuRun.getSeed(startIndex + offset), maxFrames, level)
    end
    profiler.stop()
  end)

  bot:log(string.format("%d samples, %d inside %s (%.0f%%)", total, inside, folder, inside / math.max(total, 1) * 100))
  bot:log("self time, innermost line of the CPU's own code:")
  for index, row in ipairs(sortByCount(selfCounts)) do
    if index > top then
      break
    end
    bot:log(string.format("  %5.1f%%  %s", row.count / math.max(inside, 1) * 100, row.name))
  end
  bot:log("inclusive time, by line of the CPU's own code on the stack:")
  for index, row in ipairs(sortByCount(inclusiveCounts)) do
    if index > top then
      break
    end
    bot:log(string.format("  %5.1f%%  %s", row.count / math.max(inside, 1) * 100, row.name))
  end
  for name, counter in pairs(counters) do
    if counter.missing then
      bot:log(string.format("allocs %s: no such function", name))
    else
      bot:log(string.format("allocs %s: %d calls, %.1fMB, %.2fKB a call", name, counter.calls, counter.allocated / 1024,
        counter.allocated / math.max(counter.calls, 1)))
    end
  end
end
