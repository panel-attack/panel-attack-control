--- Trace a CPU through one game of one challenge stage
--- Logs every plan the CPU commits with the board it was read on, and the board when a block lands and when the game ends. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @required cpu  A folder under common/engine/computerPlayers
--- @required stage  Which stage of the difficulty to play
--- @required seed  The seed the game is dealt from, as cpu/challenge prints it
--- @arg difficulty  Which challenge difficulty, 6 by default
--- @arg frames  How long to play at most, 36000 by default
--- @arg boards  Set to log the board every time its colours move
--- @arg where  Every this many frames a decision has been running, log where in the CPU's code it is paused
--- @arg before  A CPU that plays the game up to the handover, where cpu takes over the same stack
--- @arg handover  The clock the before CPU hands over on, 0 by default
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ChallengeMode = require("client.src.ChallengeMode")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")

return function(bot)
  local name, boards = bot:getArg("cpu"), bot:getArg("boards", "") ~= ""
  local difficulty = cpuRun.getNumberArg(bot, "difficulty", cpuRun.CHALLENGE_DIFFICULTY)
  local stage = ChallengeMode.createStages(ChallengeMode, difficulty)[cpuRun.getNumberArg(bot, "stage", 1)]
  local seed, maxFrames = cpuRun.getNumberArg(bot, "seed", 1), cpuRun.getNumberArg(bot, "frames", 36000)
  local where = cpuRun.getNumberArg(bot, "where", 0)
  local before, handover = bot:getArg("before", ""), cpuRun.getNumberArg(bot, "handover", 0)
  quietLogging.runQuietly(function()
    local mode = GameModes.getPreset(GameModes.IDs.ONE_PLAYER_CHALLENGE)
    local match = Match(GeneratorSource(seed, true), mode.matchRules)
    local stack = match:createStackWithSettings(LevelPresets.getModern(stage.playerLevel), false, "controller")
    stack:setMaxRunsPerFrame(1)
    local challenger = match:createSimulatedStackWithSettings(stage.attackSettings, stage.healthSettings)
    match:addTarget(challenger, stack)
    match:addTarget(stack, challenger)
    match:start()
    -- The player handed over to keeps the presses already spent: the arena's budget, and a planner's own count of it.
    local function seat(cpu)
      local seated = match.computerPlayers[1]
      local player = ComputerPlayer.load(cpu, stack, match)
      player.strict = false
      if seated then
        player.inputBudget = seated.inputBudget
        player.implementation.allowance = seated.implementation.allowance or player.implementation.allowance
      end
      match.computerPlayers[1] = player
      return player.implementation
    end
    local handingOver = before ~= "" and handover > 0
    local brain = seat(handingOver and before or name)

    local seen, decision, landed, previous, running = {}, nil, 0, nil, 0
    -- by rows the board holds: frames spent there, frames the raise was held, panels cleared there,
    -- each split by whether anything was on the telegraph
    local byRows, clearedBefore = {}, 0
    -- StateBasedCPU reads the telegraph in Telegraph; a CPU copied from before that split reads it in Coming
    local split, Telegraph = pcall(require, "common.engine.computerPlayers." .. name .. ".Telegraph")
    if not split then
      Telegraph = require("common.engine.computerPlayers." .. name .. ".Coming")
    end
    local Raise = require("common.engine.computerPlayers." .. name .. ".Raise")
    for _ = 1, maxFrames do
      if handingOver and stack.clock == handover then
        brain = seat(name)
        bot:log(string.format("HANDOVER at clock %d from %s to %s", stack.clock, before, name))
      end
      match:run()
      local planning = brain.planning
      if where > 0 and planning and coroutine.status(planning) == "suspended" then
        running = running + 1
        if running % where == 0 then
          bot:log(string.format("decision running %d frames at clock %d:\n%s", running, stack.clock, debug.traceback(planning)))
        end
      else
        running = 0
      end
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s): %s", stack.clock, plan.left, tostring(brain.mode), plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      if brain.heldSwap and not seen[brain.heldSwap] then
        seen[brain.heldSwap] = true
        bot:log(string.format("HELD at clock %d until %d: %s", stack.clock, brain.heldSwap.giveUpAt, brain.heldSwap.description))
      end
      local rows = Raise.rowsOccupied(stack)
      local quiet = Telegraph.of(stack, match) == nil and "quiet" or "attacked"
      byRows[rows] = byRows[rows] or {quiet = {frames = 0, raised = 0, cleared = 0, stopped = 0}, attacked = {frames = 0, raised = 0, cleared = 0, stopped = 0}}
      local tally = byRows[rows][quiet]
      tally.frames = tally.frames + 1
      tally.raised = tally.raised + (stack.manual_raise and 1 or 0)
      tally.stopped = tally.stopped + (((stack.stop_time or 0) + (stack.pre_stop_time or 0) > 0) and 1 or 0)
      tally.cleared = tally.cleared + (stack.panels_cleared - clearedBefore)
      clearedBefore = stack.panels_cleared
      local now = picture(stack, {converting = true, rowDigits = 2})
      if stack.garbageCreatedCount ~= landed or (boards and now ~= previous) or match:hasEnded() then
        landed = stack.garbageCreatedCount
        bot:log(string.format("clock %d  chain %d  stop %d  pre %d  shake %d  blocks %d", stack.clock, stack.chain_counter, stack.stop_time or 0,
                              stack.pre_stop_time or 0, stack.shake_time or 0, landed))
        bot:log(now)
      end
      previous = now
      if match:hasEnded() then
        break
      end
    end
    local winners = match:getWinners()
    bot:log(string.format("ended at %d, %s", stack.clock, (#winners == 1 and winners[1] == stack) and "won" or "lost"))
    for rows = 0, 12 do
      local at = byRows[rows]
      if at then
        bot:log(string.format("ROWS %2d  quiet: %5d frames, raise held %5d, stop time %5d, cleared %4d   attacked: %5d frames, raise held %5d, stop time %5d, cleared %4d",
                              rows, at.quiet.frames, at.quiet.raised, at.quiet.stopped, at.quiet.cleared, at.attacked.frames, at.attacked.raised,
                              at.attacked.stopped, at.attacked.cleared))
      end
    end
  end)
end
