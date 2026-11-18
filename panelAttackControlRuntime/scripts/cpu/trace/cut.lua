--- Trace a CPU through a situation cut out of a game, as cpu/cutVersusSituation logs one
--- Seats the CPU on the cut stack with the presses it had made inside the window still spent, plays the sender's part as the cut recorded it, and logs every plan the CPU commits with the board it was read on, the board when a block lands and when the game ends. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required file  A cut's log file, whose situation table is read between its "{" and "}" lines, or a Lua file returning the situation
--- @arg frames  How long to play on from the cut at most, 1200 by default
--- @arg boards  Set to log the board every time its colours move
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local CpuSituations = require("common.tests.engine.CpuSituations")

---The situation a file holds: a cut's log, or Lua returning the table.
---@param path string
---@return CpuVersusSituation
local function situationIn(path)
  local file = assert(io.open(path, "r"), "cannot open " .. path)
  local text = file:read("*a")
  file:close()
  local from, to = text:find("\n{\n"), text:find("\n}\n")
  local source = from and to and ("return " .. text:sub(from + 1, to + 1)) or text
  local chunk = assert(loadstring(source, path))

  return chunk()
end

return function(bot)
  local cpu, path, frames, boards = bot:arg("cpu"), bot:arg("file"), tonumber(bot:arg("frames", "1200")), bot:arg("boards", "") ~= ""
  local situation = situationIn(path)
  quietLogging.quietly(function()
    local match, stack, opponent = CpuSituations.encodedMatch(situation)
    local player = CpuSituations.seat(cpu, match, stack, opponent, situation)
    local allowance = player.implementation and player.implementation.allowance
    if allowance then
      for _, age in ipairs(situation.spent or {}) do
        allowance.pressed[#allowance.pressed + 1] = stack.clock - age
      end
    end
    local cut = stack.clock
    local seen, decision, landed, previous = {}, nil, 0, nil
    bot:log(string.format("cut at clock %d, played %d frames at most", cut, frames))
    while stack.clock < cut + frames and not match:hasEnded() do
      match:run()
      local brain = player.implementation or {}
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left, tostring(brain.mode), plan.description))
        end
      end
      local last = cpuWatch.lastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      local now = picture(stack, {converting = true, rowDigits = 2})
      if stack.garbageCreatedCount ~= landed or (boards and now ~= previous) then
        landed = stack.garbageCreatedCount
        bot:log(string.format("clock %d  chain %d  stop %d  pre %d  shake %d  blocks %d", stack.clock, stack.chain_counter, stack.stop_time or 0,
                              stack.pre_stop_time or 0, stack.shake_time or 0, landed))
        bot:log(now)
      end
      previous = now
    end
    bot:log(string.format("%s at clock %d, %d frames after the cut", match:hasEnded() and "DIED" or "lived", stack.clock, stack.clock - cut))
  end)
end
