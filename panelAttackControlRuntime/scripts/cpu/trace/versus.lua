--- Trace a CPU through one two-sided match against another CPU
--- Logs every plan the traced CPU commits with its mode, every chain it ends with its length, and at the end the frames
--- it spent in each mode and its chains by length. STATE_BASED_CPU_TRACE has the state-based CPU print every ranking.
--- @arg restartAt  A frame to build the traced CPU again on, as a seat does when its CPU fails a frame
--- @required cpu  The traced CPU, on the left: a folder under common/engine/computerPlayers
--- @required opponent  The CPU on the right
--- @required seed  The seed the game is dealt from
--- @arg frames  How long to play at most, 7200 by default
--- @arg level  The level both play at, 10 by default
--- @arg boards  Set to log the board every time its colors move
--- @arg replay  Set to save the game as a replay under replays/trace, to watch with replays/watch
local cpuRun = require("tools.panelAttackControlRuntime.scripts.cpu.cpuRun")
local cpuWatch = require("tools.panelAttackControlRuntime.scripts.cpu.cpuWatch")
local picture = require("tools.panelAttackControlRuntime.scripts.cpu.trace.picture")
local quietLogging = require("tools.panelAttackControlRuntime.scripts.lib.quietLogging")
local ComputerPlayer = require("common.engine.computerPlayers.computerPlayer")
local GameModes = require("common.data.GameModes")
local GeneratorSource = require("common.engine.GeneratorSource")
local LevelPresets = require("common.data.LevelPresets")
local Match = require("common.engine.Match")
local ReplayV3 = require("common.data.ReplayV3")
local json = require("common.lib.dkjson")

return function(bot)
  local name, opponent, boards = bot:getArg("cpu"), bot:getArg("opponent"), bot:getArg("boards", "") ~= ""
  local seed, maxFrames = cpuRun.getNumberArg(bot, "seed", 1), cpuRun.getNumberArg(bot, "frames", 7200)
  local levelNumber = cpuRun.getNumberArg(bot, "level", 10)
  local level = LevelPresets.getModern(levelNumber)
  quietLogging.runQuietly(function()
    local mode = GameModes.getPreset(GameModes.IDs.TWO_PLAYER_VS)
    local match = Match(GeneratorSource(seed, true), mode.matchRules)
    local stack = match:createStackWithSettings(level, false, "controller")
    local other = match:createStackWithSettings(level, false, "controller")
    stack:setMaxRunsPerFrame(1)
    other:setMaxRunsPerFrame(1)
    match:addTarget(stack, other)
    match:addTarget(other, stack)
    match:start()
    local player = ComputerPlayer.load(name, stack, match)
    player.strict = false
    match.computerPlayers[1] = player
    match.computerPlayers[2] = ComputerPlayer.load(opponent, other, match)
    local replay = bot:getArg("replay", "") ~= "" and match:createNewReplay() or nil
    local brain = player.implementation

    local seen, decision, previous = {}, nil, nil
    local byMode, chains, chain, idle = {}, {}, 0, 0
    -- actions spent by the kind of plan being pressed, and frames by how much of the allowance is left
    local Allowance = require("common.engine.computerPlayers." .. name .. ".Allowance")
    local spentBy, plansBy, pressedBefore, current = {}, {}, 0, "none"
    local left = {empty = 0, underFive = 0, underTwenty = 0, frames = 0}
    local heights = {}
    local idleDuring = {}
    local windows = {}
    local wasPopping = false
    local startTally = require("common.engine.computerPlayers." .. name .. ".Priority").tally
    for key in pairs(startTally or {}) do
      startTally[key] = 0
    end
    local restartAt = tonumber(bot:getArg("restartAt", ""))
    for _ = 1, maxFrames do
      -- what a seat does when its CPU fails a frame: a new player, built on the game as it stands
      if restartAt and stack.clock == restartAt then
        player = ComputerPlayer.load(name, stack, match)
        player.strict = false
        match.computerPlayers[1] = player
        brain = player.implementation
        bot:log("RESTARTED at clock " .. stack.clock)
      end
      match:run()
      for _, plan in ipairs(brain.queuedPlans or {}) do
        if not seen[plan] then
          seen[plan] = true
          local kind = string.match(plan.description, "^(%S+)") or "?"
          plansBy[kind] = (plansBy[kind] or 0) + 1
          bot:log(string.format("PLAN at clock %d (%d frames, mode %s, chain %d): %s", stack.clock, plan.left, tostring(brain.mode),
                                stack.chain_counter, plan.description))
        end
      end
      local last = cpuWatch.getLastDecision(brain)
      if last and last ~= decision then
        decision = last
        bot:log(decision)
      end
      local pressing = (brain.queuedPlans or {})[1]
      if pressing then
        current = string.match(pressing.description, "^(%S+)") or "?"
      end
      local pressed = #brain.allowance.pressed
      spentBy[current] = (spentBy[current] or 0) + (pressed - pressedBefore)
      pressedBefore = pressed
      local remaining = Allowance.remaining(brain.allowance, stack.clock)
      left.frames = left.frames + 1
      left.empty = left.empty + (remaining <= 0 and 1 or 0)
      if (remaining <= 0) ~= (left.dry ~= nil) then
        if remaining <= 0 then
          left.dry = stack.clock
        else
          bot:log(string.format("DRY allowance from %d to %d", left.dry, stack.clock))
          left.dry = nil
        end
      end
      left.underFive = left.underFive + (remaining < 5 and 1 or 0)
      left.underTwenty = left.underTwenty + (remaining < 20 and 1 or 0)
      local poppingNow = false
      for row = 1, #stack.panels do
        for col = 1, stack.width do
          local state = stack.panels[row][col].state
          poppingNow = poppingNow or state == "matched" or state == "popping" or state == "popped"
        end
      end
      if poppingNow ~= wasPopping then
        bot:log(string.format("POP %s at clock %d", poppingNow and "begins" or "ends", stack.clock))
        wasPopping = poppingNow
      end
      local modeName = tostring(brain.mode)
      -- how tall the board is, block included, and how tall its panels alone are, by mode
      local tall, panelsTall = 0, 0
      for row = 1, #stack.panels do
        for col = 1, stack.width do
          local panel = stack.panels[row][col]
          if panel.color ~= 0 or panel.isGarbage then
            tall = math.max(tall, row)
            if not panel.isGarbage then
              panelsTall = math.max(panelsTall, row)
            end
          end
        end
      end
      heights[modeName] = heights[modeName] or {tall = {}, panelsTall = {}, chainFrames = 0}
      local h = heights[modeName]
      local tallKey, panelsKey = math.min(tall, 12), math.min(panelsTall, 12)
      h.tall[tallKey] = (h.tall[tallKey] or 0) + 1
      h.panelsTall[panelsKey] = (h.panelsTall[panelsKey] or 0) + 1
      h.chainFrames = h.chainFrames + (stack.chain_counter > 0 and 1 or 0)
      byMode[modeName] = byMode[modeName] or {frames = 0, idle = 0}
      byMode[modeName].frames = byMode[modeName].frames + 1
      if #(brain.plannedInputs or {}) == 0 then
        local states = {}
        for row = 1, #stack.panels do
          for col = 1, stack.width do
            local panel = stack.panels[row][col]
            if panel.color ~= 0 and panel.state ~= "normal" then
              states[panel.state] = true
            end
          end
        end
        local what = "board at rest"
        if states.matched or states.popping or states.popped then
          what = "a clear popping"
        elseif states.hovering or states.falling or states.swapping or states.landing then
          what = "panels falling or landing"
        elseif next(states) then
          what = "other"
        end
        local transforming = false
        for row = 1, #stack.panels do
          for col = 1, stack.width do
            local panel = stack.panels[row][col]
            transforming = transforming or (panel.isGarbage and panel.state ~= "normal")
          end
        end
        local stop = (stack.stop_time or 0) + (stack.pre_stop_time or 0)
        local window = (transforming and "block transforming" or "no block transforming") .. ", "
          .. (stop >= 90 and "stop time 90 or more" or "little stop time") .. ", " .. (tall <= 9 and "9 rows or under" or "10 rows or over")
        windows[window] = windows[window] or {frames = 0, withTen = 0, remaining = 0}
        windows[window].frames = windows[window].frames + 1
        windows[window].withTen = windows[window].withTen + (remaining >= 10 and 1 or 0)
        windows[window].remaining = windows[window].remaining + remaining
        what = modeName .. ", " .. what .. (stack.chain_counter > 0 and ", chain running" or "")
        idleDuring[what] = (idleDuring[what] or 0) + 1
        byMode[modeName].idle = byMode[modeName].idle + 1
        idle = idle + 1
      else
        if idle >= 45 then
          bot:log(string.format("IDLE for %d frames until clock %d, mode %s, chain %d", idle, stack.clock, modeName, stack.chain_counter))
        end
        idle = 0
      end
      if stack.chain_counter > 0 then
        chain = math.max(chain, stack.chain_counter)
      elseif chain > 0 then
        chains[chain] = (chains[chain] or 0) + 1
        bot:log(string.format("CHAIN x%d ended at clock %d, mode %s", chain, stack.clock, modeName))
        chain = 0
      end
      local now = picture(stack, {converting = true, rowDigits = 2})
      if (boards and now ~= previous) or match:hasEnded() then
        bot:log(string.format("clock %d  chain %d  stop %d  pre %d", stack.clock, stack.chain_counter, stack.stop_time or 0,
                              stack.pre_stop_time or 0))
        bot:log(now)
      end
      previous = now
      if match:hasEnded() then
        break
      end
    end
    local winners = match:getWinners()
    if replay then
      replay:setDuration(match.clock)
      replay.metadata.stacks = {
        {stackIndex = 1, renderIndex = 1, wins = 0, name = name, level = levelNumber, characterId = "PA_MadamQ", panelId = "pdp_ta_common"},
        {stackIndex = 2, renderIndex = 2, wins = 0, name = opponent, level = levelNumber, characterId = "PA_MadamQ",
         panelId = "pdp_ta_common"},
      }
      ReplayV3.finalizeReplay(match, replay)
      local path = string.format("replays/trace/%s-vs-%s-seed%d.json", name, opponent, seed)
      love.filesystem.createDirectory("replays/trace")
      love.filesystem.write(path, json.encode(replay))
      bot:log("REPLAY saved to " .. love.filesystem.getSaveDirectory() .. "/" .. path)
    end
    local winner = winners[1] == stack and name or opponent
    bot:log(string.format("ended at %d, %s", stack.clock, #winners == 1 and winner .. " won" or "no winner"))
    for modeName, at in pairs(byMode) do
      bot:log(string.format("MODE %-15s %5d frames, %5d with nothing queued", modeName, at.frames, at.idle))
    end
    local tally = require("common.engine.computerPlayers." .. name .. ".Priority").tally
    if tally then
      local keys = {}
      for key in pairs(tally) do
        keys[#keys + 1] = key
      end
      table.sort(keys)
      for _, key in ipairs(keys) do
        bot:log(string.format("TALLY %-24s %10.0f", key, tally[key]))
      end
    end
    bot:log(string.format("ALLOWANCE %d frames, %d with none left, %d with under five left, %d with under twenty left", left.frames,
                          left.empty, left.underFive, left.underTwenty))
    for modeName, h in pairs(heights) do
      local a, b = {}, {}
      for rows = 0, 12 do
        a[#a + 1] = string.format("%d:%d", rows, h.tall[rows] or 0)
        b[#b + 1] = string.format("%d:%d", rows, h.panelsTall[rows] or 0)
      end
      bot:log(string.format("HEIGHT %-15s chain running %d frames", modeName, h.chainFrames))
      bot:log("HEIGHT   with block  " .. table.concat(a, " "))
      bot:log("HEIGHT   panels only " .. table.concat(b, " "))
    end
    for kind, spent in pairs(spentBy) do
      bot:log(string.format("SPENT %-14s %5d actions over %4d plans", kind, spent, plansBy[kind] or 0))
    end
    bot:log(string.format("USED %d actions in %d frames, %.0f%% of the allowance", #brain.allowance.pressed, left.frames,
                          100 * #brain.allowance.pressed / (left.frames * 76 / 600)))
    for window, at in pairs(windows) do
      bot:log(string.format("WINDOW %5d frames nothing queued, %5d of them with 10 or more actions left, mean left %.0f: %s", at.frames,
                            at.withTen, at.remaining / at.frames, window))
    end
    for what, frames in pairs(idleDuring) do
      bot:log(string.format("NOTHINGQUEUED %5d frames: %s", frames, what))
    end
    for length = 2, 20 do
      if chains[length] then
        bot:log(string.format("CHAINS x%d: %d", length, chains[length]))
      end
    end
  end)
end
