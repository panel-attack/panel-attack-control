--- Hand one stack of a saved replay to a CPU at a frame and trace what it does from there
--- Plays the replay headless to the frame on its own inputs, then drops that stack's recorded inputs after it and seats the CPU on it, while the other stack keeps playing its recorded inputs. Logs every plan the CPU commits, the board every time its colours move, the first clock it pressed something other than the replay did, and when the game ends. A decision the CPU fails is logged by the game to game.log as "skipped a failed decision".
--- @required replay  A replay file: an absolute path, or one under the save directory
--- @required frame  The clock the CPU takes the stack over at
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg player  Which of the replay's stacks the CPU takes over, 1 by default
--- @arg frames  How long to play after the takeover at most, 600 by default
--- @arg where  Every this many frames a decision has been running, log where in the CPU's code it is paused
--- @flag spent  Count the presses the replay made inside the input window as spent, in the arena's budget and in the CPU's own allowance when it keeps one
--- @flag restart  Count them in the arena's budget only, as the game's CPU seat does when it rebuilds a CPU whose frame overran: the new CPU's own allowance starts empty
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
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

local function describeStack(stack)
  return string.format("clock %d  stop %d  pre-stop %d  shake %d  health %d  chain %d  cursor r%d c%d", stack.clock, stack.stop_time,
    stack.pre_stop_time or 0, stack.shake_time, stack.health or 0, stack.chain_counter or 0, stack.cur_row, stack.cur_col)
end

-- The first clock after the takeover the CPU pressed something other than the replay did, or how far they agree.
local function describeDivergence(recorded, played, from)
  local last = from
  for at = from + 1, #played do
    if recorded[at] == nil then
      break
    end
    if played[at] ~= recorded[at] then
      return string.format("diverged from the replay at clock %d: pressed %s where it pressed %s", at, tostring(played[at]),
        tostring(recorded[at]))
    end
    last = at
  end

  return string.format("pressed what the replay pressed through clock %d", last)
end

return function(bot)
  local path = bot:getArg("replay")
  local frame = cpuRun.getNumberArg(bot, "frame", 0)
  local index = cpuRun.getNumberArg(bot, "player", 1)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 600)
  local name = bot:getArg("cpu")
  local where = cpuRun.getNumberArg(bot, "where", 0)
  local restart = bot:getArg("restart")
  local spent = bot:getArg("spent") or restart

  quietLogging.runQuietly(function()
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
    while stack.clock < frame and not match:hasEnded() do
      match:run()
    end
    local recorded = {}
    for at = #stack.confirmedInput, stack.clock + 1, -1 do
      recorded[at] = stack.confirmedInput[at]
      stack.confirmedInput[at] = nil
    end
    local player = ComputerPlayer.load(name, stack, match)
    player.strict = false
    match.computerPlayers[index] = player
    local brain = player.implementation
    if spent then
      local found, Allowance = pcall(require, "common.engine.computerPlayers." .. name .. ".Allowance")
      local window = found and Allowance.WINDOW or 600
      for at = math.max(1, stack.clock - window + 1), stack.clock do
        player.inputBudget:press(stack.confirmedInput[at], at)
      end
      if found and brain.allowance and not restart then
        for _, age in ipairs(player.inputBudget:ages(stack.clock)) do
          Allowance.press(brain.allowance, stack.clock - age)
        end
      end
    end
    bot:log(string.format("%s takes over stack %d at clock %d", name, index, stack.clock))

    local seen, decision, previous, running = {}, nil, nil, 0
    for _ = 1, maxFrames do
      local now = picture(stack, {rowDigits = 2})
      if now ~= previous then
        bot:log(describeStack(stack) .. string.format("  decisions %d  queued %d  input %s", brain.decisions or -1, #(brain.plannedInputs or {}),
          tostring(stack.confirmedInput[stack.clock])) .. "\n" .. now)
        previous = now
      end
      if match:hasEnded() then
        break
      end
      match:run()
      local planning = brain.planning
      if where > 0 and planning and coroutine.status(planning) == "suspended" then
        running = (running or 0) + 1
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
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left or -1, tostring(brain.mode), plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
    end
    bot:log(describeStack(stack))
    bot:log(describeDivergence(recorded, stack.confirmedInput, frame))
    local lines = {}
    for i, each in ipairs(match.stacks) do
      lines[#lines + 1] = string.format("stack %d: game over clock %d", i, each.game_over_clock or -1)
    end
    bot:log(table.concat(lines, "; "))
  end)
end
