--- Trace a CPU through one training game, board by board
--- Large Garbage. Logs the board every time its colors move, and every plan the CPU commits. STATE_BASED_CPU_AUDIT in
--- the environment lifts the frame budget, and STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @arg seed  Which game to play, counted from 0, 0 by default
--- @arg frames  The longest the game may run, 7200 by default
--- @arg level  The level it plays at, 10 by default
--- @arg width  How wide each block is, 6 by default
--- @arg height  How tall each block is, 12 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local ThinkBudget = require("common.engine.computerPlayers.ThinkBudget")

---The rows of block staged for the stack or on their way to it.
---@param stack table
---@return integer
local function countIncomingRows(stack)
  local rows = 0
  for _, garbage in ipairs(stack.incomingGarbage.stagedGarbage) do
    rows = rows + garbage.height
  end
  for _, delivery in pairs(stack.incomingGarbage.garbageInTransit) do
    for _, garbage in ipairs(delivery) do
      rows = rows + garbage.height
    end
  end

  return rows
end

return function(bot)
  local cpu = bot:getArg("cpu")
  -- the seed a runner's first game plays is the one counted here as 0
  local seed = cpuRun.getSeed(cpuRun.getNumberArg(bot, "seed", 0) + 1)
  local maxFrames = cpuRun.getNumberArg(bot, "frames", 7200)
  local level = cpuRun.getNumberArg(bot, "level", 10)
  local width = cpuRun.getNumberArg(bot, "width", 6)
  local height = cpuRun.getNumberArg(bot, "height", 12)

  quietLogging.runQuietly(function()
    local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_TRAINING)
    local match = Match(GeneratorSource(seed, true), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(level), false, "controller")
    stack:setMaxRunsPerFrame(1)
    local attacker = match:createSimulatedStackWithSettings(cpuRun.createBasicTrainingMode(width, height))
    match:addTarget(attacker, stack)
    match:start()
    local player = ComputerPlayer.load(cpu, stack, match)
    player.strict = false
    -- STATE_BASED_CPU_AUDIT plays every plan on offer on the engine, which no frame budget covers
    local auditing = os.getenv("STATE_BASED_CPU_AUDIT") ~= nil
    if auditing then
      player.thinkBudget = ThinkBudget.new(math.huge)
    end
    match.computerPlayers[1] = player
    local brain = player.implementation
    local watch = cpuWatch.on(brain, {audit = auditing, tracing = os.getenv("STATE_BASED_CPU_TRACE") ~= nil})
    bot:log(string.format("%s training seed %d", cpu, seed))

    local previous, seen, decision = nil, {}, nil
    for _ = 1, maxFrames do
      match:run()
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s%s): %s", stack.clock, plan.left, tostring(brain.mode),
                                brain.scarce and " scarce" or "", plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      local now = picture(stack, {converting = true, rowDigits = 2})
      if now ~= previous then
        bot:log(string.format("clock %d  cursor %d,%d  chain %d  stop %d  pre %d  shake %d  incoming %d", stack.clock, stack.cur_row,
                              stack.cur_col, stack.chain_counter, stack.stop_time or 0, stack.pre_stop_time or 0, stack.shake_time or 0,
                              countIncomingRows(stack)))
        bot:log(now)
        previous = now
      end
      if match:hasEnded() then
        bot:log("ended at clock " .. stack.clock)
        local found = watch and watch.found or brain.found or {}
        bot:log(string.format("found: prepared %d spared %d refilled %d downstack %d blocks %d", found.prepared or 0, found.spared or 0,
                              found.refilled or 0, found.downstack or 0, found.blocks or 0))
        break
      end
    end
  end)
end
