--- Trace a CPU through a situation cut out of a game, as cpu/cutVersusSituation logs one
--- Seats the CPU on the cut stack with the presses it had made inside the window still spent, plays the sender's part
--- as the cut recorded it, and logs every plan the CPU commits with the board it was read on, the board when a block
--- lands and when the game ends. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required file  A cut's log file, whose situation table is read between its "{" and "}" lines, or a Lua file returning the situation
--- @arg frames  How long to play on from the cut at most, 1200 by default
--- @arg boards  Set to log the board every time its colors move
--- @arg why  Set to log why each plan a ranking looked at was passed over
--- @arg where  Every this many frames a decision has been running, log where in the CPU's code it is paused
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local diskFiles = require("tools.panelAttackControlRuntime.scripts.lib.diskFiles")
local CpuSituations = require("common.tests.engine.CpuSituations")

---The situation a file holds: a cut's log, or Lua returning the table.
---@param path string
---@return CpuVersusSituation
local function loadSituation(path)
  local text = assert(diskFiles.readFile(path), "cannot open " .. path)
  local from, to = text:find("\n{\n"), text:find("\n}\n")
  local source = from and to and ("return " .. text:sub(from + 1, to + 1)) or text
  local chunk = assert(loadstring(source, path))

  return chunk()
end

return function(bot)
  local cpu, path = bot:getArg("cpu"), bot:getArg("file")
  local frames, boards = tonumber(bot:getArg("frames", "1200")), bot:getArg("boards", "") ~= ""
  local where = tonumber(bot:getArg("where", "0"))
  local why = bot:getArg("why", "") ~= ""
  local situation = loadSituation(path)
  quietLogging.runQuietly(function()
    local match, stack, opponent = CpuSituations.encodedMatch(situation)
    local player = CpuSituations.seat(cpu, match, stack, opponent, situation)
    local allowance = player.implementation and player.implementation.allowance
    if allowance and #allowance.pressed == 0 then
      for _, age in ipairs(situation.spent or {}) do
        allowance.pressed[#allowance.pressed + 1] = stack.clock - age
      end
    end
    local cut = stack.clock
    if why and player.implementation then
      player.implementation.alternativesListener = function(ranked, _, context, passedOver)
        for index, answer in ipairs(ranked) do
          local reason = passedOver and passedOver[answer]
          if reason and index <= 6 then
            bot:log(string.format("PASSED %d at clock %d (read %d): %s %s", index, stack.clock, context.readAt, tostring(answer.name),
                                  reason))
          end
        end
      end
    end
    -- the lines the stack sends, estimated the way the game's analytics count them: each chain link a line, each combo its
    -- estimated lines
    local sent = {lines = 0}
    stack:connectSignal("matched", sent, function(tally, _, _, isChainLink, comboSize)
      if isChainLink then
        tally.lines = tally.lines + 1
      end
      if comboSize >= 4 then
        tally.lines = tally.lines + stack.getEstimatedGarbageLinesForCombo(comboSize)
      end
    end)
    local seen, decision, landed, previous, running = {}, nil, 0, nil, 0
    bot:log(string.format("cut at clock %d, played %d frames at most, the window holding %d of the CPU's presses (%d spent at the cut)",
                          cut, frames, allowance and #allowance.pressed - allowance.oldest + 1 or -1, #(situation.spent or {})))
    while stack.clock < cut + frames and not match:hasEnded() do
      match:run()
      local brain = player.implementation or {}
      local planning = brain.planning
      if where > 0 and planning and coroutine.status(planning) == "suspended" then
        running = running + 1
        if running % where == 0 then
          bot:log(string.format("decision %d running %d frames at clock %d:\n%s", brain.decisions or -1, running, stack.clock,
            debug.traceback(planning)))
        end
      else
        running = 0
      end
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left, tostring(brain.mode),
                                plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      local now = picture(stack, {converting = true, rowDigits = 2})
      if stack.garbageCreatedCount ~= landed or (boards and now ~= previous) then
        landed = stack.garbageCreatedCount
        bot:log(string.format("clock %d  chain %d  stop %d  pre %d  shake %d  blocks %d", stack.clock, stack.chain_counter,
                              stack.stop_time or 0, stack.pre_stop_time or 0, stack.shake_time or 0, landed))
        bot:log(now)
      end
      previous = now
    end
    bot:log(string.format("%s at clock %d, %d frames after the cut", match:hasEnded() and "DIED" or "lived", stack.clock,
                          stack.clock - cut))
    bot:log(string.format("SENT %d lines over %d frames", sent.lines, stack.clock - cut))
  end)
end
