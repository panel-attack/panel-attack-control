--- Play two CPUs and list the challenger's slow frames with what happened inside each: the board passes it made and
--- the JIT's trace work (traces started, compiled, aborted, flushes, and the time between a trace's start and its end).
--- Finds whether a frame was slow because the CPU did too much work or because the JIT was recording and compiling.
--- @required cpu  The challenger, a folder under common/engine/computerPlayers
--- @required opponent  The other player, a folder under common/engine/computerPlayers
--- @arg seeds  How many seeds to play, 5 by default
--- @arg frames  The longest a game may run, 7200 by default
--- @arg start  How many seeds to skip first, 0 by default
--- @arg rounds  How many times to play the same seeds in one process, 1 by default: a frame slow only the first time was
---               slow on code the JIT had not compiled yet
--- @arg jitopt  LuaJIT options to set over the game's own before playing, separated by commas (hotloop=200,hotexit=50)
--- @arg level  The level both play at, 10 by default
--- @arg over  The frame time in milliseconds a frame is listed above, 4 by default
--- @arg trace  1 to listen to the JIT's trace events (adds a little time to every trace), 1 by default
--- @arg gaps  milliseconds: with a CPU that reads the global MODEM_GAP_PROBE, list each slow frame's stretches between two
---             pauses longer than this, with where the stretch ended, 0 (off) by default
--- @arg profile  1 to sample every 1ms and compare where slow frames and the rest spend their samples, 0 by default
--- @arg aborts  1 to list each slow frame's longest traces and every abort with its reason and where it started, 0 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local Match = require("common.engine.Match")
local profiler = require("jit.profile")
local jitUtil = require("jit.util")
local hasVmdef, vmdef = pcall(require, "jit.vmdef")

local MILLIS = 1000
local VM_STATES = {N = "compiled", I = "interpreted", C = "C function", G = "collector", J = "JIT compiler"}

---Samples taken while `frame.active` is set, kept in the frame until it is known whether the frame was slow.
local function makeSampler(frame, folder)
  return function(thread, samples, vmstate)
    if not frame.active then
      return
    end
    local stack = profiler.dumpstack(thread, "pF\n", -30)
    local innermost = "outside " .. folder
    for line in string.gmatch(stack, "[^\n]+") do
      if string.find(line, folder, 1, true) then
        innermost = line
      end
    end
    frame.samples[#frame.samples + 1] = (VM_STATES[vmstate] or vmstate) .. "|" .. innermost
    frame.sampleCount = frame.sampleCount + samples
  end
end

local function tallySamples(into, samples)
  for _, key in ipairs(samples) do
    local state, place = string.match(key, "^([^|]*)|(.*)$")
    into.total = into.total + 1
    into.states[state] = (into.states[state] or 0) + 1
    into.places[place] = (into.places[place] or 0) + 1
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

local function report(bot, title, sampled, top)
  bot:log(string.format("%s: %d samples", title, sampled.total))
  for _, row in ipairs(sortByCount(sampled.states)) do
    bot:log(string.format("  %5.1f%%  %s", row.count / math.max(sampled.total, 1) * 100, row.name))
  end
  for index, row in ipairs(sortByCount(sampled.places)) do
    if index > top then
      break
    end
    bot:log(string.format("  %5.1f%%  %s", row.count / math.max(sampled.total, 1) * 100, row.name))
  end
end

local function getBoardPasses(name)
  local found, board = pcall(require, "common.engine.computerPlayers." .. name .. ".Board")
  if found and type(board) == "table" and type(board.passes) == "number" then
    return board.passes
  end

  return 0
end

---Where a function's bytecode at `pc` comes from, as source:line.
local function placeOf(func, pc)
  local info = jitUtil.funcinfo(func, pc)
  return string.format("%s:%s", tostring(info.source), tostring(info.currentline))
end

---Counts the JIT's trace events while `frame.active` is set, and the time from each trace start to its stop or abort.
---With `frame.events` set, each trace's place, outcome and time is kept too, the abort's reason with it.
local function traceListener(frame)
  local startedAt, startedPlace
  return function(what, _, func, pc, otr, oex)
    if not frame.active then
      return
    end
    local now = love.timer.getTime()
    if what == "start" then
      frame.starts = frame.starts + 1
      startedAt = now
      startedPlace = frame.events and placeOf(func, pc)
    elseif what == "stop" or what == "abort" then
      if what == "stop" then
        frame.stops = frame.stops + 1
      else
        frame.aborts = frame.aborts + 1
      end
      if startedAt then
        frame.traceTime = frame.traceTime + (now - startedAt)
        if frame.events then
          local reason = "compiled"
          if what == "abort" then
            local message = hasVmdef and vmdef.traceerr[otr] or ("error " .. tostring(otr))
            reason = "aborted: " .. (string.find(message, "%", 1, true) and string.format(message, oex) or message) .. " at "
                     .. placeOf(func, pc)
          end
          frame.events[#frame.events + 1] = {time = now - startedAt, place = startedPlace, reason = reason}
        end
        startedAt = nil
      end
    elseif what == "flush" then
      frame.flushes = frame.flushes + 1
    end
  end
end

local function resetFrame(frame)
  frame.starts, frame.stops, frame.aborts, frame.flushes, frame.traceTime = 0, 0, 0, 0, 0
  frame.samples, frame.sampleCount = {}, 0
  if frame.events then
    frame.events = {}
  end
end

---Lists a slow frame's traces taking longest, and every abort.
local function reportEvents(bot, frame)
  table.sort(frame.events, function(a, b)
    return a.time > b.time
  end)
  for index, event in ipairs(frame.events) do
    if index <= 8 or string.find(event.reason, "aborted", 1, true) then
      bot:log(string.format("    trace %.2fms from %s %s", event.time * MILLIS, event.place, event.reason))
    end
  end
end

local function play(bot, gameIndex, challenger, opponent, seed, maxFrames, level, over, frame, totals)
  collectgarbage("collect")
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
  local player = ComputerPlayer.load(challenger, left, match)
  match.computerPlayers[1] = player
  match.computerPlayers[2] = ComputerPlayer.load(opponent, right, match)

  local implementation = player.implementation
  local getInput = implementation.getInput
  implementation.getInput = function(self)
    resetFrame(frame)
    local passesBefore = getBoardPasses(challenger)
    local probe = frame.gapProbe
    if probe then
      probe.found = {}
      probe.last = love.timer.getTime()
      probe.lastPasses = passesBefore
    end
    frame.active = true
    if frame.sample then
      profiler.start("fi1", frame.sample)
    end
    local startedAt = love.timer.getTime()
    local input = getInput(self)
    local elapsed = (love.timer.getTime() - startedAt) * MILLIS
    if frame.sample then
      profiler.stop()
    end
    frame.active = false
    local passes = getBoardPasses(challenger) - passesBefore
    totals.frames = totals.frames + 1
    totals.time = totals.time + elapsed
    totals.traceTime = totals.traceTime + frame.traceTime * MILLIS
    totals.starts = totals.starts + frame.starts
    if passes >= 60 then
      totals.full = totals.full + 1
      totals.fullTime = totals.fullTime + elapsed
      local bucket = math.floor(elapsed)
      totals.fullBuckets[bucket] = (totals.fullBuckets[bucket] or 0) + 1
    end
    if elapsed > over then
      tallySamples(totals.slowSamples, frame.samples)
      totals.slow = totals.slow + 1
      totals.slowTraceTime = totals.slowTraceTime + frame.traceTime * MILLIS
      totals.slowTime = totals.slowTime + elapsed
      bot:log(string.format("game %d seed %d frame %d: %.2fms passes %d traces started %d compiled %d aborted %d flushes %d trace time %.2fms",
        gameIndex, seed, left.clock, elapsed, passes, frame.starts, frame.stops, frame.aborts, frame.flushes, frame.traceTime * MILLIS))
      if frame.events then
        reportEvents(bot, frame)
      end
      if probe then
        local tail = love.timer.getTime() - probe.last
        if tail > probe.limit then
          probe.found[#probe.found + 1] = {gap = tail, passes = getBoardPasses(challenger) - probe.lastPasses, site = "to the frame's end"}
        end
        for _, found in ipairs(probe.found) do
          bot:log(string.format("    stretch %.2fms passes %d ending at %s", found.gap * MILLIS, found.passes,
            (string.gsub(found.site, "\n%s*", " <- "))))
        end
      end
    else
      tallySamples(totals.otherSamples, frame.samples)
    end
    return input
  end

  for _ = 1, maxFrames do
    match:run()
    if match:hasEnded() then
      break
    end
  end

  return player.thinkBudget.worstCharge, player.thinkBudget.overrunCount
end

return function(bot)
  local challenger = bot:getArg("cpu")
  local opponent = bot:getArg("opponent")
  local seedCount = cpuRun.getNumberArg(bot, "seeds", 5)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local startIndex = cpuRun.getNumberArg(bot, "start", 0)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local over = cpuRun.getNumberArg(bot, "over", 4)
  local rounds = cpuRun.getNumberArg(bot, "rounds", 1)
  local jitOptions = bot:getArg("jitopt")
  if jitOptions and jit then
    for option in string.gmatch(jitOptions, "[^,]+") do
      jit.opt.start(option)
    end
  end
  local listen = cpuRun.getNumberArg(bot, "trace", 1) == 1
  local profiling = cpuRun.getNumberArg(bot, "profile", 0) == 1
  local gaps = cpuRun.getNumberArg(bot, "gaps", 0)
  cpuRun.applySwitches(bot)

  local frame = {active = false, events = cpuRun.getNumberArg(bot, "aborts", 0) == 1 and {} or nil}
  resetFrame(frame)
  if gaps > 0 then
    frame.gapProbe = {limit = gaps / MILLIS, found = {}, last = 0, lastPasses = 0}
    rawset(_G, "MODEM_GAP_PROBE", frame.gapProbe)
  end
  if listen and jit then
    jit.attach(traceListener(frame), "trace")
  end

  bot:log(string.format("slow frames (over %.1fms) of %s vs %s at level %d, trace events %s, jit options %s", over, challenger,
    opponent, level, listen and "on" or "off", jitOptions or "the game's"))
  local slowSamples = {total = 0, states = {}, places = {}}
  local otherSamples = {total = 0, states = {}, places = {}}
  if profiling then
    frame.sample = makeSampler(frame, "computerPlayers/" .. challenger .. "/")
  end
  quietLogging.runQuietly(function()
    for game = 1, seedCount * rounds do
      local offset = (game - 1) % seedCount + 1
      local totals = {frames = 0, time = 0, traceTime = 0, starts = 0, slow = 0, slowTime = 0, slowTraceTime = 0, full = 0, fullTime = 0, fullBuckets = {},
                      slowSamples = slowSamples, otherSamples = otherSamples}
      local seed = cpuRun.getSeed(startIndex + offset)
      local worst, overruns = play(bot, game, challenger, opponent, seed, maxFrames, level, over, frame, totals)
      bot:log(string.format("game %d seed %d: frames asked %d think %.0fms trace time %.0fms traces started %d; slow frames %d taking %.0fms of which trace time %.0fms; worst %.2fms overruns %d",
        game, seed, totals.frames, totals.time, totals.traceTime, totals.starts, totals.slow, totals.slowTime,
        totals.slowTraceTime, worst * MILLIS, overruns))
      local buckets = {}
      for bucket = 0, 12 do
        buckets[#buckets + 1] = string.format("%d-%dms %d", bucket, bucket + 1, totals.fullBuckets[bucket] or 0)
      end
      bot:log(string.format("  frames of 60+ passes %d, mean %.2fms: %s", totals.full, totals.fullTime / math.max(totals.full, 1),
        table.concat(buckets, ", ")))
    end
  end)
  if profiling then
    report(bot, "samples in slow frames", slowSamples, 40)
    report(bot, "samples in the other frames", otherSamples, 40)
  end
end
