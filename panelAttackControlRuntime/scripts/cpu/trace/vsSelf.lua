--- Trace a CPU through one vs self game, plan by plan
--- Logs every plan the CPU commits with the frames of input it queues and the allowance left when it was queued, every chain it ends, and the board at each plan from a chosen frame on. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required seed  The seed the game is dealt from, as cpu/vsSelf prints it
--- @arg frames  How long to play at most, 7200 by default
--- @arg level  The level it plays at, 10 by default
--- @arg from  The frame from which the board is logged at every plan, never by default
--- @arg detail  A frame range, such as 2270-2360, over which the queue and the press are logged every frame
--- @arg cell  A row,col such as 7,1 whose neighbourhood is logged with the detail, with the cursor
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.quietLogging")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

return function(bot)
  local name = bot:arg("cpu")
  local seed, maxFrames = cpuRun.number(bot, "seed", 1), cpuRun.number(bot, "frames", 7200)
  local from = cpuRun.number(bot, "from", math.huge)
  local level = LevelPresets.getModern(cpuRun.number(bot, "level", 10))
  quietLogging.quietly(function()
    local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_VS_SELF)
    local match = Match(GeneratorSource(seed, true), mode.matchRules)
    local stack = match:createStackWithSettings(level, false, "controller")
    stack:setMaxRunsPerFrame(1)
    match:addTarget(stack, stack)
    match:start()
    local player = ComputerPlayer.load(name, stack, match)
    player.strict = false
    match.computerPlayers[1] = player
    local brain = player.implementation
    local Allowance = require("common.engine.computerPlayers." .. name .. ".Allowance")
    local detailFrom, detailTo = string.match(bot:arg("detail", ""), "^(%d+)-(%d+)$")
    detailFrom, detailTo = tonumber(detailFrom) or math.huge, tonumber(detailTo) or -1
    local lastInput, asked = nil, nil
    local getInput = brain.getInput
    brain.getInput = function(self)
      lastInput, asked = getInput(self), self.stack.clock
      return lastInput
    end

    local seen, decision, chain = {}, nil, 0
    for _ = 1, maxFrames do
      match:run()
      local remaining = Allowance.remaining(brain.allowance, stack.clock)
      if stack.clock >= detailFrom and stack.clock <= detailTo then
        local head = (brain.queuedPlans or {})[1]
        bot:log(string.format("  frame %d input %s asked %s queued %d allowance %d hold %s head %s dropped %d landed %d heldTooLong %d heldAtPress %d swaps %d",
                              stack.clock, tostring(lastInput), tostring(asked == stack.clock), #brain.plannedInputs, remaining,
                              tostring(brain.holdUntilLive),
                              head and string.format("left %d started %s heldSince %s relies %d", head.left, tostring(head.started),
                                                     tostring(head.heldSince), head.reliesOn and #head.reliesOn or 0) or "none",
                              brain.asks.dropped, brain.asks.landed, brain.found.heldTooLong, brain.found.heldAtPress, stack.swapCount or 0))
        local cell = bot:arg("cell", "")
        local row, col = string.match(cell, "^(%d+),(%d+)$")
        if row then
          local parts = {}
          for r = tonumber(row) - 1, tonumber(row) + 1 do
            for c = tonumber(col), tonumber(col) + 1 do
              local p = stack.panels[r] and stack.panels[r][c]
              if p then
                parts[#parts + 1] = string.format("r%dc%d=%d:%s%s", r, c, p.color, p.state, p.isGarbage and "G" or "")
              end
            end
          end
          bot:log("    " .. table.concat(parts, " ") .. " cursor " .. stack.cur_row .. "," .. stack.cur_col)
        end
      end
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, %d allowance left, %d queued, mode %s, chain %d, stop %d): %s", stack.clock,
                                plan.left, remaining, #brain.plannedInputs, tostring(brain.mode), stack.chain_counter,
                                (stack.stop_time or 0) + (stack.pre_stop_time or 0), plan.description))
          if stack.clock >= from then
            bot:log(picture(stack, {converting = true, rowDigits = 2}))
          end
        end
      end
      if brain.lastDecision and brain.lastDecision ~= decision then
        decision = brain.lastDecision
        bot:log(decision)
      end
      if stack.chain_counter > 0 then
        chain = math.max(chain, stack.chain_counter)
      elseif chain > 0 then
        bot:log(string.format("CHAIN x%d ended at clock %d, %d allowance left", chain, stack.clock, remaining))
        chain = 0
      end
      if match:hasEnded() then
        break
      end
    end
    bot:log(string.format("ended at %d", stack.clock))
    bot:log(picture(stack, {converting = true, rowDigits = 2}))
  end)
end
