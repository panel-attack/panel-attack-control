--- Trace a CPU through one variation of one situation
--- Logs every plan the CPU commits with the board it was read on, and the board when a block lands and when the game
--- ends. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required name  The variation's whole name, as cpu/situations prints it
--- @arg boards  Set to log the board every time its colors move
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local CpuSituations = require("common.tests.engine.CpuSituations")
local situations = require("common.tests.engine.StateBasedCPUSituations")

return function(bot)
  local cpu, wanted, boards = bot:getArg("cpu"), bot:getArg("name"), bot:getArg("boards", "") ~= ""
  quietLogging.runQuietly(function()
    for _, situation in ipairs(situations) do
      for _, variation in ipairs(CpuSituations.variations(situation)) do
        if variation.name == wanted then
          local seen, decision, landed, previous = {}, nil, 0, nil
          local result = CpuSituations.play(cpu, variation, function(stack, player)
            player.strict = false
            local brain = player.implementation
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
              bot:log(string.format("clock %d  chain %d  stop %d  pre %d  shake %d", stack.clock, stack.chain_counter, stack.stop_time or 0,
                                    stack.pre_stop_time or 0, stack.shake_time or 0))
              bot:log(now)
            end
            previous = now
          end)
          bot:log(string.format("%s after %d frames, block=%d", result.alive and "lived" or "DIED", result.frames, result.garbageCleared))
        end
      end
    end
  end)
end
